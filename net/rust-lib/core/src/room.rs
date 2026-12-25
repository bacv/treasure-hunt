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
const MAX_GONE: usize = 256;
const COORD_LIMIT: f32 = 100_000.0;

#[derive(Debug, Clone, PartialEq, Serialize)]
pub struct Peer {
    pub name: String,
    pub p: [f32; 3],
    pub yaw: f32,
    pub anim: u8,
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

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Pose {
    pub p: [f32; 3],
    pub yaw: f32,
    pub anim: u8,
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
    sent: Option<(Pose, u64)>,
}

fn clip(text: &str, max: usize) -> String {
    text.chars()
        .filter(|c| {
            !c.is_control() && !matches!(c, '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        })
        .take(max)
        .collect()
}

fn moved(a: &Pose, b: &Pose) -> bool {
    let distance: f32 = a.p.iter().zip(b.p).map(|(x, y)| (x - y) * (x - y)).sum();
    distance > 0.0025 || (a.yaw - b.yaw).abs() > 0.05 || a.anim != b.anim
}

impl Room {
    pub fn new(world: &str, name: &str, key: SigningKey, budget: Budget) -> Self {
        Self {
            world: world.to_owned(),
            name: clip(name, NAME_MAX_CHARS),
            key,
            interval_ms: 1000,
            heartbeat_ms: 10_000,
            budget,
            peers: BTreeMap::new(),
            gone: BTreeMap::new(),
            chat: VecDeque::new(),
            last_seq: 0,
            sent: None,
        }
    }

    pub fn me(&self) -> String {
        wire::public_hex(&self.key)
    }

    fn next_seq(&mut self, now_ms: u64) -> u64 {
        self.last_seq = now_ms.max(self.last_seq + 1);
        self.last_seq
    }

    pub fn movement(&mut self, pose: Pose, now_ms: u64) -> Option<Vec<u8>> {
        if let Some((last, at)) = self.sent {
            let since = now_ms.saturating_sub(at);
            if since < self.interval_ms || (!moved(&last, &pose) && since < self.heartbeat_ms) {
                return None;
            }
        }
        if !self.budget.take(now_ms, 5.0) {
            return None;
        }
        self.sent = Some((pose, now_ms));
        let body = Body::Move {
            world: self.world.clone(),
            name: self.name.clone(),
            seq: self.next_seq(now_ms),
            p: pose.p,
            yaw: pose.yaw,
            anim: pose.anim,
        };
        Some(wire::seal(&self.key, &body))
    }

    pub fn say(&mut self, text: &str, now_ms: u64) -> Option<Vec<u8>> {
        let text = clip(text.trim(), CHAT_MAX_CHARS);
        if text.is_empty() || !self.budget.take(now_ms, 0.0) {
            return None;
        }
        let seq = self.next_seq(now_ms);
        self.push(Line {
            from: self.me(),
            name: self.name.clone(),
            seq,
            text: text.clone(),
        });
        let body = Body::Chat {
            world: self.world.clone(),
            name: self.name.clone(),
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

    fn push(&mut self, line: Line) {
        if self
            .chat
            .iter()
            .any(|l| l.from == line.from && l.seq == line.seq)
        {
            return;
        }
        let at = self.chat.partition_point(|l| l.seq <= line.seq);
        self.chat.insert(at, line);
        while self.chat.len() > CHAT_KEEP {
            self.chat.pop_front();
        }
    }

    pub fn receive(&mut self, bytes: &[u8], live: bool, now_ms: u64) -> bool {
        let Some((from, body)) = wire::open(bytes) else {
            return false;
        };
        if from == self.me() {
            return false;
        }
        match body {
            Body::Chat {
                world,
                name,
                seq,
                text,
            } if world == self.world && seq <= now_ms + CLOCK_SKEW_MS => {
                self.push(Line {
                    from,
                    name: clip(&name, NAME_MAX_CHARS),
                    seq,
                    text: clip(&text, CHAT_MAX_CHARS),
                });
                true
            }
            Body::Move {
                world,
                name,
                seq,
                p,
                yaw,
                anim,
            } if world == self.world && live && seq.abs_diff(now_ms) <= CLOCK_SKEW_MS => {
                let sane = p.iter().all(|c| c.is_finite() && c.abs() < COORD_LIMIT);
                let old = self.peers.get(&from).is_some_and(|peer| peer.seq >= seq)
                    || self.gone.get(&from).is_some_and(|left| *left >= seq);
                self.expire(now_ms);
                let full = self.peers.len() >= MAX_PEERS && !self.peers.contains_key(&from);
                if !sane || !yaw.is_finite() || old || full {
                    return false;
                }
                let peer = Peer {
                    name: clip(&name, NAME_MAX_CHARS),
                    p,
                    yaw,
                    anim,
                    seq,
                    seen_ms: now_ms,
                };
                self.peers.insert(from, peer);
                true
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
                let current = self.peers.get(&from).is_some_and(|peer| peer.seq < seq);
                if current {
                    self.peers.remove(&from);
                }
                current
            }
            _ => false,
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

    fn pose(x: f32) -> Pose {
        Pose {
            p: [x, 0.0, 0.0],
            yaw: 0.0,
            anim: 0,
        }
    }

    #[test]
    fn movement_is_throttled_and_heartbeats() {
        let mut a = room(1);
        assert!(a.movement(pose(0.0), T).is_some());
        assert!(a.movement(pose(1.0), T + 500).is_none());
        assert!(a.movement(pose(1.0), T + 1000).is_some());
        assert!(a.movement(pose(1.0), T + 2000).is_none());
        assert!(a.movement(pose(1.0), T + 11_000).is_some());
    }

    #[test]
    fn a_peer_appears_moves_and_leaves() {
        let (mut a, mut b) = (room(1), room(2));
        let first = a.movement(pose(1.0), T).unwrap();
        let second = a.movement(pose(2.0), T + 1000).unwrap();
        assert!(b.receive(&second, true, T + 1100));
        assert!(!b.receive(&first, true, T + 1200));
        assert_eq!(b.peers(T + 1200)[&a.me()].p[0], 2.0);
        assert!(b.receive(&a.leave(T + 2000), true, T + 2100));
        assert!(b.peers(T + 2100).is_empty());
    }

    #[test]
    fn a_move_that_arrives_after_leave_does_not_bring_the_peer_back() {
        let (mut a, mut b) = (room(1), room(2));
        let first = a.movement(pose(1.0), T).unwrap();
        let late = a.movement(pose(2.0), T + 1000).unwrap();
        let leave = a.leave(T + 1500);
        assert!(b.receive(&first, true, T + 100));
        assert!(b.receive(&leave, true, T + 2000));
        assert!(!b.receive(&late, true, T + 7000));
        assert!(b.peers(T + 7000).is_empty());
        let back = a.movement(pose(3.0), T + 8000).unwrap();
        assert!(b.receive(&back, true, T + 8100));
        assert_eq!(b.peers(T + 8100).len(), 1);
    }

    #[test]
    fn silent_and_historic_peers_are_not_shown() {
        let (mut a, mut b) = (room(1), room(2));
        let m = a.movement(pose(1.0), T).unwrap();
        assert!(!b.receive(&m, false, T));
        assert!(b.receive(&m, true, T));
        assert!(b.peers(T + PEER_TIMEOUT_MS).is_empty());
    }

    #[test]
    fn chat_is_deduplicated_ordered_and_cleaned() {
        let (mut a, mut b) = (room(1), room(2));
        let one = a.say("one", T).unwrap();
        let two = a.say("tw\u{202e}o\n", T + 1).unwrap();
        for m in [&two, &one, &two] {
            assert!(b.receive(m, false, T + 5));
        }
        let text: Vec<_> = b.chat().map(|l| l.text.as_str()).collect();
        assert_eq!(text, ["one", "two"]);
    }

    #[test]
    fn budget_keeps_a_reserve_for_chat() {
        let mut a = room(1);
        a.interval_ms = 0;
        a.budget = Budget::new(600, 600, 8);
        let sent = (0..20)
            .filter(|i| a.movement(pose(*i as f32), T).is_some())
            .count();
        assert_eq!(sent, 3);
        assert!(a.say("still here", T).is_some());
    }

    #[test]
    fn a_sender_cannot_be_renamed_by_changing_the_case_of_its_key() {
        let (mut a, mut b) = (room(1), room(2));
        let good = String::from_utf8(a.say("hello", T).unwrap()).unwrap();
        let renamed = good.replace(&a.me(), &a.me().to_uppercase());
        assert_ne!(renamed, good);
        assert!(!b.receive(renamed.as_bytes(), true, T));
        assert!(!a.receive(renamed.as_bytes(), true, T));
        assert!(b.receive(good.as_bytes(), true, T));
    }

    #[test]
    fn forged_and_foreign_messages_are_dropped() {
        let (mut a, mut b) = (room(1), room(2));
        let good = String::from_utf8(a.say("hello", T).unwrap()).unwrap();
        assert!(!b.receive(good.replace("hello", "jello").as_bytes(), true, T));
        b.world = "other".into();
        assert!(!b.receive(good.as_bytes(), true, T));
        assert!(!b.receive(&vec![b'x'; wire::MAX_WIRE + 1], true, T));
    }
}
