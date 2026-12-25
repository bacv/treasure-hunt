pub use crate::wire::Sample;
use crate::wire::{self, Body};
use ed25519_dalek::SigningKey;
use serde::Serialize;
use serde_json::Value;
use std::collections::{BTreeMap, VecDeque};

pub const PEER_TIMEOUT_MS: u64 = 30_000;
pub const CLOCK_SKEW_MS: u64 = 120_000;
pub const CHAT_KEEP: usize = 100;
pub const CHAT_MAX_CHARS: usize = 280;
pub const NAME_MAX_CHARS: usize = 24;
pub const MAX_PEERS: usize = 64;
pub const PATH_MAX: usize = 16;
pub const EXTRA_MAX: usize = 1500;
pub const STEP_MS: u64 = 200;
pub const FEED_MIN_MS: u64 = 20;
const TIME_AHEAD_MS: u64 = 1000;
const SEEN_KEEP: usize = 512;
const HELD_MAX: usize = 64;
const MAX_GONE: usize = 256;
const COORD_LIMIT: f32 = 1000.0;

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Peer {
    pub name: String,
    pub at: Sample,
    pub seq: u64,
    pub seen_ms: u64,
    #[serde(skip)]
    direct_seq: u64,
    #[serde(skip)]
    time: u64,
    #[serde(skip)]
    told: u64,
    #[serde(skip)]
    shown: u64,
    #[serde(skip)]
    seen: VecDeque<u64>,
    #[serde(skip)]
    held: Vec<Value>,
}

#[derive(Debug, Default, Clone, PartialEq, Serialize)]
pub struct Stats {
    pub direct: u64,
    pub relayed: u64,
    pub repeated: u64,
    pub thinned: u64,
    pub extras: u64,
    pub extras_repeated: u64,
}

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Line {
    pub from: String,
    pub name: String,
    pub seq: u64,
    pub text: String,
}

#[derive(Debug, PartialEq)]
pub enum Heard {
    Nothing,
    Chat(Line),
    Move {
        id: String,
        name: String,
        path: Vec<Sample>,
        times: Vec<u64>,
        seq: u64,
        extra: Vec<Value>,
    },
    Left(String),
}

#[derive(Clone, Copy, PartialEq)]
enum Way {
    Direct,
    Timed,
    Guessed,
}

#[derive(Debug)]
pub struct Budget {
    capacity: f64,
    per_ms: f64,
    tokens: f64,
    at_ms: u64,
}

impl Budget {
    pub fn new(messages: u32, epoch_s: u32, burst: u32) -> Self {
        Self {
            capacity: f64::from(burst),
            per_ms: f64::from(messages) / (f64::from(epoch_s) * 1000.0),
            tokens: f64::from(burst),
            at_ms: 0,
        }
    }

    pub fn state(&self) -> (f64, u64) {
        (self.tokens, self.at_ms)
    }

    pub fn resume(&mut self, tokens: f64, at_ms: u64) {
        self.tokens = tokens.clamp(0.0, self.capacity);
        self.at_ms = at_ms;
    }

    pub fn take(&mut self, now_ms: u64, reserve: f64) -> bool {
        let elapsed = now_ms.saturating_sub(self.at_ms) as f64;
        self.at_ms = self.at_ms.max(now_ms);
        self.tokens = (self.tokens + elapsed * self.per_ms).min(self.capacity);
        if self.tokens < 1.0 + reserve {
            return false;
        }
        self.tokens -= 1.0;
        true
    }
}

pub struct Room {
    pub world: String,
    pub name: String,
    pub key: SigningKey,
    pub interval_ms: u64,
    pub heartbeat_ms: u64,
    pub budget: Budget,
    pub feed_ms: u64,
    pub stats: Stats,
    peers: BTreeMap<String, Peer>,
    gone: BTreeMap<String, u64>,
    chat: VecDeque<Line>,
    last_seq: u64,
    sent: Option<(Sample, u64)>,
}

fn clip(text: &str, max: usize) -> String {
    text.chars()
        .filter(|c| {
            !c.is_control() && !matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
        .take(max)
        .collect()
}

fn moved(a: &Sample, b: &Sample) -> bool {
    let distance = (a.0 - b.0).powi(2) + (a.1 - b.1).powi(2) + (a.2 - b.2).powi(2);
    distance > 0.0025 || (a.3 - b.3).abs() > 0.05 || a.4 != b.4
}

fn sane(sample: &Sample) -> bool {
    [sample.0, sample.1, sample.2, sample.3, sample.5]
        .iter()
        .all(|c| c.is_finite() && c.abs() < COORD_LIMIT)
}

impl Room {
    pub fn new(world: &str, name: &str, key: SigningKey, budget: Budget) -> Self {
        Self {
            world: world.to_owned(),
            name: clip(name, NAME_MAX_CHARS),
            key,
            interval_ms: 1400,
            heartbeat_ms: 10_000,
            budget,
            feed_ms: STEP_MS,
            stats: Stats::default(),
            peers: BTreeMap::new(),
            gone: BTreeMap::new(),
            chat: VecDeque::new(),
            last_seq: 0,
            sent: None,
        }
    }

    pub fn rename(&mut self, name: &str) {
        let name = clip(name.trim(), NAME_MAX_CHARS);
        if !name.is_empty() {
            self.name = name;
        }
    }

    pub fn me(&self) -> String {
        wire::public_hex(&self.key)
    }

    pub fn next_seq(&mut self, now_ms: u64) -> u64 {
        self.last_seq = now_ms.max(self.last_seq + 1);
        self.last_seq
    }

    pub fn movement(
        &mut self,
        path: Vec<Sample>,
        now_ms: u64,
    ) -> Result<Option<Vec<u8>>, Vec<Sample>> {
        self.movement_with(path, Vec::new(), String::new(), 0, now_ms)
    }

    pub fn movement_with(
        &mut self,
        mut path: Vec<Sample>,
        mut times: Vec<u64>,
        extra: String,
        en: u64,
        now_ms: u64,
    ) -> Result<Option<Vec<u8>>, Vec<Sample>> {
        path.drain(..path.len().saturating_sub(PATH_MAX));
        times.drain(..times.len().saturating_sub(path.len()));
        let Some(end) = path.last().copied() else {
            return Ok(None);
        };
        if let Some((last, at)) = self.sent {
            let since = now_ms.saturating_sub(at);
            if since < self.interval_ms {
                return Err(path);
            }
            if extra.is_empty()
                && since < self.heartbeat_ms
                && !path.iter().any(|sample| moved(&last, sample))
            {
                return Ok(None);
            }
        }
        if !self.budget.take(now_ms, 5.0) {
            return Err(path);
        }
        self.sent = Some((end, now_ms));
        let body = Body::Move {
            world: self.world.clone(),
            name: self.name.clone(),
            seq: self.next_seq(now_ms),
            path,
            extra,
            times,
            en,
        };
        Ok(Some(wire::seal(&self.key, &body)))
    }

    pub fn say(&mut self, text: &str, now_ms: u64) -> Option<Vec<u8>> {
        self.say_as(&self.name.clone(), text, now_ms)
    }

    pub fn say_as(&mut self, name: &str, text: &str, now_ms: u64) -> Option<Vec<u8>> {
        let name = clip(name, NAME_MAX_CHARS);
        let text = clip(text.trim(), CHAT_MAX_CHARS);
        if text.is_empty() || !self.budget.take(now_ms, 0.0) {
            return None;
        }
        let seq = self.next_seq(now_ms);
        self.push(Line {
            from: self.me(),
            name: name.clone(),
            seq,
            text: text.clone(),
        });
        let body = Body::Chat {
            world: self.world.clone(),
            name: name.clone(),
            seq,
            text,
        };
        Some(wire::seal(&self.key, &body))
    }

    pub fn leave(&mut self, now_ms: u64) -> Vec<u8> {
        let body = Body::Leave {
            world: self.world.clone(),
            seq: self.next_seq(now_ms),
        };
        wire::seal(&self.key, &body)
    }

    fn push(&mut self, line: Line) -> bool {
        if self
            .chat
            .iter()
            .any(|l| l.from == line.from && l.seq == line.seq)
        {
            return false;
        }
        let at = self.chat.partition_point(|l| l.seq <= line.seq);
        self.chat.insert(at, line);
        while self.chat.len() > CHAT_KEEP {
            self.chat.pop_front();
        }
        true
    }

    pub fn receive(&mut self, bytes: &[u8], live: bool, now_ms: u64) -> Heard {
        let Some((from, body)) = wire::open(bytes) else {
            return Heard::Nothing;
        };
        if from == self.me() {
            return Heard::Nothing;
        }
        match body {
            Body::Chat {
                world,
                name,
                seq,
                text,
            } if world == self.world && seq <= now_ms + CLOCK_SKEW_MS => {
                let line = Line {
                    from,
                    name: clip(&name, NAME_MAX_CHARS),
                    seq,
                    text: clip(&text, CHAT_MAX_CHARS),
                };
                if self.push(line.clone()) {
                    Heard::Chat(line)
                } else {
                    Heard::Nothing
                }
            }
            Body::Move {
                world,
                name,
                seq,
                path,
                extra,
                times,
                en,
            } if world == self.world && live && seq.abs_diff(now_ms) <= CLOCK_SKEW_MS => {
                let old = self.peers.get(&from).is_some_and(|peer| peer.seq >= seq);
                if old || extra.len() > EXTRA_MAX || path.len() > PATH_MAX || path.is_empty() {
                    return Heard::Nothing;
                }
                let timed = times.len() == path.len()
                    && times.windows(2).all(|pair| pair[0] < pair[1])
                    && times.iter().all(|time| *time <= seq + TIME_AHEAD_MS);
                let last = path.len() as u64 - 1;
                let samples = path.iter().enumerate().map(|(i, sample)| {
                    let guess = seq.saturating_sub((last - i as u64) * STEP_MS);
                    (*sample, if timed { times[i] } else { guess })
                });
                let extras = serde_json::from_str::<Vec<Value>>(&extra).unwrap_or_default();
                let extras = extras.into_iter().enumerate();
                let extras = extras.map(|(i, one)| ((en > 0).then(|| en + i as u64), one));
                let path = Heard::Move {
                    id: from.clone(),
                    name,
                    path: Vec::new(),
                    times: Vec::new(),
                    seq,
                    extra: Vec::new(),
                };
                let way = if timed { Way::Timed } else { Way::Guessed };
                let heard = self.admit(path, samples.collect(), extras.collect(), way, now_ms);
                if let Some(peer) = self.peers.get_mut(&from).filter(|_| heard.is_some()) {
                    peer.seq = seq;
                }
                heard.flatten().unwrap_or(Heard::Nothing)
            }
            Body::Leave { world, seq }
                if world == self.world && live && seq.abs_diff(now_ms) <= CLOCK_SKEW_MS =>
            {
                self.depart(&from, seq, now_ms);
                self.part(from, seq)
            }
            _ => Heard::Nothing,
        }
    }

    fn part(&mut self, from: String, seq: u64) -> Heard {
        let left = |peer: &Peer| peer.seq.max(peer.direct_seq) < seq;
        if self.peers.get(&from).is_some_and(left) {
            self.peers.remove(&from);
            Heard::Left(from)
        } else {
            Heard::Nothing
        }
    }

    pub fn receive_direct(
        &mut self,
        from: &str,
        name: &str,
        seq: u64,
        sample: (Sample, u64),
        extras: Vec<(u64, Value)>,
        now_ms: u64,
    ) -> Heard {
        let old = self
            .peers
            .get(from)
            .is_some_and(|peer| peer.direct_seq >= seq);
        let size: usize = extras.iter().map(|(_, one)| one.to_string().len()).sum();
        if old || from == self.me() || sample.1 > seq + TIME_AHEAD_MS || size > EXTRA_MAX {
            return Heard::Nothing;
        }
        let extras = extras.into_iter().map(|(id, one)| (Some(id), one));
        let path = Heard::Move {
            id: from.to_owned(),
            name: name.to_owned(),
            path: Vec::new(),
            times: Vec::new(),
            seq,
            extra: Vec::new(),
        };
        let heard = self.admit(path, vec![sample], extras.collect(), Way::Direct, now_ms);
        if let Some(peer) = self.peers.get_mut(from).filter(|_| heard.is_some()) {
            peer.direct_seq = seq;
        }
        heard.flatten().unwrap_or(Heard::Nothing)
    }

    pub fn left_direct(&mut self, from: &str, seq: u64, now_ms: u64) -> Heard {
        self.depart(from, seq, now_ms);
        self.part(from.to_owned(), seq)
    }

    fn depart(&mut self, from: &str, seq: u64, now_ms: u64) {
        self.gone
            .retain(|_, left| left.abs_diff(now_ms) <= CLOCK_SKEW_MS);
        if self.gone.len() < MAX_GONE || self.gone.contains_key(from) {
            let left = self.gone.entry(from.to_owned()).or_insert(seq);
            *left = seq.max(*left);
        }
    }

    fn admit(
        &mut self,
        empty: Heard,
        samples: Vec<(Sample, u64)>,
        extras: Vec<(Option<u64>, Value)>,
        way: Way,
        now_ms: u64,
    ) -> Option<Option<Heard>> {
        let Heard::Move { id, name, seq, .. } = empty else {
            return None;
        };
        self.expire(now_ms);
        let full = self.peers.len() >= MAX_PEERS && !self.peers.contains_key(&id);
        let end = samples.last()?.0;
        if full
            || self.gone.get(&id).is_some_and(|left| *left >= seq)
            || !samples.iter().all(|(sample, _)| sane(sample))
        {
            return None;
        }
        let name = clip(&name, NAME_MAX_CHARS);
        let peer = self.peers.entry(id.clone()).or_insert(Peer {
            name: name.clone(),
            at: end,
            seq: 0,
            seen_ms: now_ms,
            direct_seq: 0,
            time: 0,
            told: 0,
            shown: 0,
            seen: VecDeque::new(),
            held: Vec::new(),
        });
        peer.name = name.clone();
        peer.seen_ms = now_ms;
        for (mark, one) in extras {
            if mark.is_some_and(|mark| peer.seen.contains(&mark)) {
                self.stats.extras_repeated += 1;
                continue;
            }
            if let Some(mark) = mark {
                peer.seen.push_back(mark);
                if peer.seen.len() > SEEN_KEEP {
                    peer.seen.pop_front();
                }
            }
            if peer.held.len() < HELD_MAX {
                peer.held.push(one);
                self.stats.extras += 1;
            }
        }
        let slack = (self.feed_ms / 4).min(30);
        let (mut path, mut times) = (Vec::new(), Vec::new());
        for (sample, time) in samples {
            let time = if way == Way::Guessed {
                time.max(peer.told + 1)
            } else if time <= peer.time {
                self.stats.repeated += 1;
                continue;
            } else {
                time
            };
            peer.time = peer.time.max(time);
            peer.at = sample;
            if way != Way::Guessed && time + slack < peer.told + self.feed_ms {
                self.stats.thinned += 1;
                continue;
            }
            peer.told = time;
            path.push(sample);
            times.push(time);
        }
        if path.is_empty() {
            return Some(None);
        }
        if way == Way::Direct {
            self.stats.direct += path.len() as u64;
        } else {
            self.stats.relayed += path.len() as u64;
        }
        peer.shown = seq.max(peer.shown + 1);
        Some(Some(Heard::Move {
            id,
            name,
            path,
            times,
            seq: peer.shown,
            extra: std::mem::take(&mut peer.held),
        }))
    }

    fn expire(&mut self, now_ms: u64) {
        self.peers
            .retain(|_, peer| now_ms.saturating_sub(peer.seen_ms) < PEER_TIMEOUT_MS);
    }

    pub fn peers(&mut self, now_ms: u64) -> &BTreeMap<String, Peer> {
        self.expire(now_ms);
        &self.peers
    }

    pub fn chat(&self) -> impl Iterator<Item = &Line> {
        self.chat.iter()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const T: u64 = 1_000_000_000;

    fn room(n: u8) -> Room {
        Room::new(
            "w",
            "p",
            SigningKey::from_bytes(&[n; 32]),
            Budget::new(600, 600, 20),
        )
    }

    fn path(x: f32) -> Vec<Sample> {
        vec![Sample(x, 0.0, 0.0, 0.0, 0, 0.0)]
    }

    #[test]
    fn movement_is_throttled_and_heartbeats() {
        let mut a = room(1);
        assert!(a.movement(path(0.0), T).unwrap().is_some());
        assert_eq!(a.movement(path(1.0), T + 500), Err(path(1.0)));
        assert!(a.movement(path(1.0), T + 1400).unwrap().is_some());
        assert_eq!(a.movement(path(1.0), T + 2800), Ok(None));
        assert!(a.movement(path(1.0), T + 11_400).unwrap().is_some());
    }

    #[test]
    fn a_peer_appears_moves_and_leaves() {
        let (mut a, mut b) = (room(1), room(2));
        let first = a.movement(path(1.0), T).unwrap().unwrap();
        let second = a.movement(path(2.0), T + 1400).unwrap().unwrap();
        assert!(matches!(
            b.receive(&second, true, T + 1500),
            Heard::Move { .. }
        ));
        assert_eq!(b.receive(&first, true, T + 1600), Heard::Nothing);
        assert_eq!(b.peers(T + 1600)[&a.me()].at.0, 2.0);
        assert_eq!(
            b.receive(&a.leave(T + 2000), true, T + 2100),
            Heard::Left(a.me())
        );
        assert!(b.peers(T + 2100).is_empty());
    }

    #[test]
    fn a_move_that_arrives_after_leave_does_not_bring_the_peer_back() {
        let (mut a, mut b) = (room(1), room(2));
        let first = a.movement(path(1.0), T).unwrap().unwrap();
        let late = a.movement(path(2.0), T + 1400).unwrap().unwrap();
        let leave = a.leave(T + 1500);
        assert!(matches!(
            b.receive(&first, true, T + 100),
            Heard::Move { .. }
        ));
        assert_eq!(b.receive(&leave, true, T + 2000), Heard::Left(a.me()));
        assert_eq!(b.receive(&late, true, T + 7000), Heard::Nothing);
        assert!(b.peers(T + 7000).is_empty());
        let back = a.movement(path(3.0), T + 8000).unwrap().unwrap();
        assert!(matches!(
            b.receive(&back, true, T + 8100),
            Heard::Move { .. }
        ));
    }

    #[test]
    fn a_sender_cannot_be_renamed_by_changing_the_case_of_its_key() {
        let (mut a, mut b) = (room(1), room(2));
        let good = String::from_utf8(a.say("hello", T).unwrap()).unwrap();
        let renamed = good.replace(&a.me(), &a.me().to_uppercase());
        assert_ne!(renamed, good);
        assert_eq!(b.receive(renamed.as_bytes(), true, T), Heard::Nothing);
        assert_eq!(a.receive(renamed.as_bytes(), true, T), Heard::Nothing);
        assert!(matches!(
            b.receive(good.as_bytes(), true, T),
            Heard::Chat(_)
        ));
    }

    #[test]
    fn a_path_is_bounded_and_must_be_finite() {
        let (mut a, mut b) = (room(1), room(2));
        let long = a.movement(vec![path(1.0)[0]; 40], T).unwrap().unwrap();
        let Heard::Move { path: kept, .. } = b.receive(&long, true, T) else {
            panic!("not a move");
        };
        assert_eq!(kept.len(), PATH_MAX);
        let far = a.movement(path(5000.0), T + 1400).unwrap().unwrap();
        assert_eq!(b.receive(&far, true, T + 1400), Heard::Nothing);
    }

    #[test]
    fn silent_and_historic_peers_are_not_shown() {
        let (mut a, mut b) = (room(1), room(2));
        let m = a.movement(path(1.0), T).unwrap().unwrap();
        assert_eq!(b.receive(&m, false, T), Heard::Nothing);
        assert!(matches!(b.receive(&m, true, T), Heard::Move { .. }));
        assert!(b.peers(T + PEER_TIMEOUT_MS).is_empty());
    }

    #[test]
    fn chat_is_deduplicated_ordered_and_cleaned() {
        let (mut a, mut b) = (room(1), room(2));
        let one = a.say("one", T).unwrap();
        let two = a.say("tw\u{202e}o\n", T + 1).unwrap();
        let heard = [&two, &one, &two].map(|m| b.receive(m, false, T + 5));
        assert_eq!(heard[2], Heard::Nothing);
        assert!(heard[..2].iter().all(|h| matches!(h, Heard::Chat(_))));
        let text: Vec<_> = b.chat().map(|l| l.text.as_str()).collect();
        assert_eq!(text, ["one", "two"]);
    }

    #[test]
    fn budget_keeps_a_reserve_for_chat() {
        let mut a = room(1);
        a.interval_ms = 0;
        a.budget = Budget::new(600, 600, 8);
        let sent = (0..20)
            .filter(|i| matches!(a.movement(path(*i as f32), T), Ok(Some(_))))
            .count();
        assert_eq!(sent, 3);
        assert!(a.say("still here", T).is_some());
    }

    fn timed(room: &mut Room, times: &[u64], extra: &str, en: u64) -> Vec<u8> {
        let path = times
            .iter()
            .map(|t| path((*t - T) as f32 / 1000.0)[0])
            .collect();
        let now = *times.last().unwrap();
        room.movement_with(path, times.to_vec(), extra.into(), en, now)
            .unwrap()
            .unwrap()
    }

    fn near(room: &mut Room, from: &Room, time: u64, extras: Vec<(u64, Value)>) -> Heard {
        let at = path((time - T) as f32 / 1000.0)[0];
        room.receive_direct(&from.me(), "p", time, (at, time), extras, time)
    }

    fn shown(heard: Heard) -> (Vec<u64>, Vec<Value>) {
        match heard {
            Heard::Move { times, extra, .. } => (times, extra),
            _ => (Vec::new(), Vec::new()),
        }
    }

    #[test]
    fn a_sample_that_arrives_both_ways_is_shown_once() {
        let (mut a, mut b) = (room(1), room(2));
        assert_eq!(shown(near(&mut b, &a, T, vec![])).0, [T]);
        assert_eq!(shown(near(&mut b, &a, T + 200, vec![])).0, [T + 200]);
        let slow = timed(&mut a, &[T, T + 200], "", 0);
        assert_eq!(b.receive(&slow, true, T + 900), Heard::Nothing);
        assert_eq!(b.stats.repeated, 2);
        assert_eq!(near(&mut b, &a, T + 200, vec![]), Heard::Nothing);
        assert_eq!(near(&mut b, &a, T + 100, vec![]), Heard::Nothing);
        let first = timed(&mut a, &[T + 1400, T + 1600], "", 0);
        assert_eq!(
            shown(b.receive(&first, true, T + 1700)).0,
            [T + 1400, T + 1600]
        );
        assert_eq!(near(&mut b, &a, T + 1600, vec![]), Heard::Nothing);
        assert_eq!((b.stats.direct, b.stats.relayed), (2, 2));
    }

    #[test]
    fn the_slow_path_takes_over_when_the_direct_one_stops_and_gives_way_again() {
        let (mut a, mut b) = (room(1), room(2));
        for n in 0..8 {
            assert_eq!(shown(near(&mut b, &a, T + n * 200, vec![])).0.len(), 1);
        }
        let overlap = timed(&mut a, &[T + 1200, T + 1400, T + 1600, T + 1800], "", 0);
        assert_eq!(
            shown(b.receive(&overlap, true, T + 2400)).0,
            [T + 1600, T + 1800]
        );
        let slow = timed(&mut a, &[T + 3200, T + 3400], "", 0);
        assert_eq!(
            shown(b.receive(&slow, true, T + 4000)).0,
            [T + 3200, T + 3400]
        );
        assert_eq!(shown(near(&mut b, &a, T + 3600, vec![])).0, [T + 3600]);
        assert_eq!(b.peers(T + 3600)[&a.me()].at.0, 3.6);
    }

    #[test]
    fn a_fast_direct_feed_is_thinned_to_what_the_game_asked_for() {
        let (a, mut b) = (room(1), room(2));
        let count = |b: &mut Room, start: u64| {
            (0..40)
                .filter(|n| !shown(near(b, &a, start + n * 50, vec![])).0.is_empty())
                .count()
        };
        assert_eq!(count(&mut b, T), 10);
        b.feed_ms = 50;
        assert_eq!(count(&mut b, T + 2000), 40);
        b.feed_ms = 100;
        assert_eq!(count(&mut b, T + 4000), 20);
        assert_eq!(b.stats.thinned, 50);
    }

    #[test]
    fn an_extra_is_shown_once_whichever_way_it_comes_and_waits_for_a_shown_sample() {
        let (mut a, mut b) = (room(1), room(2));
        let stone = |n: u64| serde_json::json!({"k": "stone", "n": n});
        assert_eq!(
            shown(near(&mut b, &a, T, vec![(7, stone(7))])).1,
            [stone(7)]
        );
        assert_eq!(
            near(&mut b, &a, T + 50, vec![(7, stone(7)), (8, stone(8))]),
            Heard::Nothing
        );
        assert_eq!(
            near(&mut b, &a, T + 100, vec![(8, stone(8))]),
            Heard::Nothing
        );
        assert_eq!(shown(near(&mut b, &a, T + 200, vec![])).1, [stone(8)]);
        let text = serde_json::json!([stone(7), stone(8), stone(9)]).to_string();
        let slow = timed(&mut a, &[T, T + 200], &text, 7);
        assert_eq!(b.receive(&slow, true, T + 900), Heard::Nothing);
        assert_eq!(shown(near(&mut b, &a, T + 1000, vec![])).1, [stone(9)]);
        assert_eq!((b.stats.extras, b.stats.extras_repeated), (3, 4));
        let unmarked = timed(&mut a, &[T + 1600], &text, 0);
        assert_eq!(shown(b.receive(&unmarked, true, T + 1700)).1.len(), 3);
    }

    #[test]
    fn direct_moves_out_of_order_or_after_a_goodbye_are_dropped() {
        let (a, mut b) = (room(1), room(2));
        let mine = b.me();
        assert_eq!(shown(near(&mut b, &a, T + 400, vec![])).0, [T + 400]);
        assert_eq!(near(&mut b, &a, T + 200, vec![]), Heard::Nothing);
        let at = path(1.0)[0];
        assert_eq!(
            b.receive_direct(&mine, "p", T + 600, (at, T + 600), vec![], T + 600),
            Heard::Nothing
        );
        assert_eq!(
            b.receive_direct(&a.me(), "p", T + 600, (at, T + 900_000), vec![], T + 600),
            Heard::Nothing
        );
        assert_eq!(
            b.receive_direct(
                &a.me(),
                "p",
                T + 600,
                (path(5000.0)[0], T + 600),
                vec![],
                T + 600
            ),
            Heard::Nothing
        );
        assert_eq!(
            b.left_direct(&a.me(), T + 1000, T + 1000),
            Heard::Left(a.me())
        );
        assert_eq!(near(&mut b, &a, T + 800, vec![]), Heard::Nothing);
        assert!(b.peers(T + 1000).is_empty());
        assert_eq!(shown(near(&mut b, &a, T + 1200, vec![])).0, [T + 1200]);
    }

    #[test]
    fn older_clients_read_the_new_move_and_their_moves_still_play() {
        #[derive(serde::Deserialize)]
        struct Envelope {
            b: String,
        }
        #[derive(serde::Deserialize)]
        struct Old {
            t: String,
            world: String,
            name: String,
            seq: u64,
            path: Vec<Sample>,
            #[serde(default)]
            extra: String,
        }
        let (mut a, mut b) = (room(1), room(2));
        let new = timed(&mut a, &[T, T + 200], "[1]", 9);
        let envelope: Envelope = serde_json::from_slice(&new).unwrap();
        let old: Old = serde_json::from_str(&envelope.b).unwrap();
        assert_eq!(
            (old.t.as_str(), old.world.as_str(), old.name.as_str()),
            ("move", "w", "p")
        );
        assert_eq!(
            (old.seq, old.path.len(), old.extra.as_str()),
            (T + 200, 2, "[1]")
        );
        let plain = a
            .movement(vec![path(1.0)[0]; 3], T + 1600)
            .unwrap()
            .unwrap();
        assert!(!String::from_utf8(plain.clone()).unwrap().contains("times"));
        assert_eq!(
            shown(b.receive(&plain, true, T + 1700)).0,
            [T + 1200, T + 1400, T + 1600]
        );
        let close = a
            .movement(vec![path(2.0)[0]; 9], T + 3000)
            .unwrap()
            .unwrap();
        let (times, _) = shown(b.receive(&close, true, T + 3100));
        assert_eq!(times.len(), 9);
        assert!(times.windows(2).all(|pair| pair[0] < pair[1]) && times[0] > T + 1600);
        let wrong = Body::Move {
            world: "w".into(),
            name: "p".into(),
            seq: T + 5000,
            path: path(1.0),
            extra: String::new(),
            times: vec![T + 900_000],
            en: 0,
        };
        let heard = b.receive(&wire::seal(&a.key, &wrong), true, T + 5000);
        assert_eq!(shown(heard).0, [T + 5000]);
    }

    #[test]
    fn forged_and_foreign_messages_are_dropped() {
        let (mut a, mut b) = (room(1), room(2));
        let good = String::from_utf8(a.say("hello", T).unwrap()).unwrap();
        let forged = good.replace("hello", "jello");
        assert_eq!(b.receive(forged.as_bytes(), true, T), Heard::Nothing);
        b.world = "other".into();
        assert_eq!(b.receive(good.as_bytes(), true, T), Heard::Nothing);
        let huge = vec![b'x'; wire::MAX_WIRE + 1];
        assert_eq!(b.receive(&huge, true, T), Heard::Nothing);
    }
}
