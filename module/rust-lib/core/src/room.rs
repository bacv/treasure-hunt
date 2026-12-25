pub use crate::wire::Sample;
use crate::wire::{self, Body};
use ed25519_dalek::SigningKey;
use serde::Serialize;
use std::collections::{BTreeMap, VecDeque};

pub const PEER_TIMEOUT_MS: u64 = 30_000;
pub const CLOCK_SKEW_MS: u64 = 120_000;
pub const CHAT_KEEP: usize = 100;
pub const CHAT_MAX_CHARS: usize = 280;
pub const NAME_MAX_CHARS: usize = 24;
pub const MAX_PEERS: usize = 64;
pub const PATH_MAX: usize = 16;
pub const EXTRA_MAX: usize = 1500;
const MAX_GONE: usize = 256;
const COORD_LIMIT: f32 = 1000.0;

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Peer {
    pub name: String,
    pub at: Sample,
    pub seq: u64,
    pub seen_ms: u64,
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
        extra: String,
    },
    Left(String),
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

    fn next_seq(&mut self, now_ms: u64) -> u64 {
        self.last_seq = now_ms.max(self.last_seq + 1);
        self.last_seq
    }

    pub fn movement(
        &mut self,
        path: Vec<Sample>,
        now_ms: u64,
    ) -> Result<Option<Vec<u8>>, Vec<Sample>> {
        self.movement_with(path, String::new(), now_ms)
    }

    pub fn movement_with(
        &mut self,
        mut path: Vec<Sample>,
        extra: String,
        now_ms: u64,
    ) -> Result<Option<Vec<u8>>, Vec<Sample>> {
        path.drain(..path.len().saturating_sub(PATH_MAX));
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
            } if world == self.world && live && seq.abs_diff(now_ms) <= CLOCK_SKEW_MS => {
                let old = self.peers.get(&from).is_some_and(|peer| peer.seq >= seq)
                    || self.gone.get(&from).is_some_and(|left| *left >= seq);
                self.expire(now_ms);
                let full = self.peers.len() >= MAX_PEERS && !self.peers.contains_key(&from);
                let end = path.last().copied();
                if old
                    || full
                    || extra.len() > EXTRA_MAX
                    || path.len() > PATH_MAX
                    || !path.iter().all(sane)
                {
                    return Heard::Nothing;
                }
                let Some(at) = end else {
                    return Heard::Nothing;
                };
                let name = clip(&name, NAME_MAX_CHARS);
                let peer = Peer {
                    name: name.clone(),
                    at,
                    seq,
                    seen_ms: now_ms,
                };
                self.peers.insert(from.clone(), peer);
                Heard::Move {
                    id: from,
                    name,
                    path,
                    extra,
                }
            }
            Body::Leave { world, seq }
                if world == self.world && live && seq.abs_diff(now_ms) <= CLOCK_SKEW_MS =>
            {
                self.gone
                    .retain(|_, left| left.abs_diff(now_ms) <= CLOCK_SKEW_MS);
                if self.gone.len() < MAX_GONE || self.gone.contains_key(&from) {
                    let left = self.gone.entry(from.clone()).or_insert(seq);
                    *left = seq.max(*left);
                }
                if self.peers.get(&from).is_some_and(|peer| peer.seq < seq) {
                    self.peers.remove(&from);
                    Heard::Left(from)
                } else {
                    Heard::Nothing
                }
            }
            _ => Heard::Nothing,
        }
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
