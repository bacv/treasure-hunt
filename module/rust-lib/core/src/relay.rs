use crate::hunt::{Answer, Claim, Hunt};
use crate::room::Budget;
use crate::wire::{self, Body};
use ed25519_dalek::SigningKey;
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::ops::Bound::{Excluded, Unbounded};

const REPEAT_MS: u64 = 2_000;
const RECHECK: usize = 1024;
const WINNER_REST: u8 = 4;

type Id = (String, String);

#[derive(Debug, Clone, PartialEq)]
pub struct Entry {
    pub claim: Claim,
    pub found: bool,
    pub place: u32,
}

#[derive(Default)]
pub struct Board {
    entries: Vec<Entry>,
    index: BTreeMap<Id, usize>,
    wrong: BTreeMap<String, usize>,
    finders: usize,
}

impl Board {
    pub fn add(&mut self, claim: Claim, found: bool) -> Option<&Entry> {
        let id = id(&claim);
        if self.index.contains_key(&id) {
            return None;
        }
        self.index.insert(id, self.entries.len());
        let place = if found {
            self.finders += 1;
            self.finders
        } else {
            *self.wrong.entry(claim.player.clone()).or_default() += 1;
            self.entries.len() + 1
        };
        let place = u32::try_from(place).unwrap_or(u32::MAX);
        self.entries.push(Entry {
            claim,
            found,
            place,
        });
        self.entries.last()
    }

    pub fn entries(&self) -> &[Entry] {
        &self.entries
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Limits {
    pub per_player: usize,
    pub waiting: usize,
    pub finders: usize,
    pub posts: usize,
    pub posts_per_hour: u32,
    pub burst: u32,
    pub ahead: usize,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            per_player: 256,
            waiting: 8192,
            finders: 1024,
            posts: 20_000,
            posts_per_hour: 1200,
            burst: 256,
            ahead: 256,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Heard {
    Queued,
    Known,
    Invalid,
    Refused(&'static str),
}

struct Held {
    found: bool,
    bytes: Vec<u8>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Post {
    Announcement(Vec<u8>),
    Claim(Id, Vec<u8>),
}

impl Post {
    pub fn bytes(&self) -> &[u8] {
        match self {
            Self::Announcement(bytes) | Self::Claim(_, bytes) => bytes,
        }
    }
}

pub struct Relay {
    hunt: Hunt,
    answer: Answer,
    organiser: SigningKey,
    limits: Limits,
    board: Board,
    announced: bool,
    announcing: bool,
    finders: VecDeque<(Id, Vec<u8>)>,
    lines: BTreeMap<String, VecDeque<(String, Vec<u8>)>>,
    held: usize,
    turn: String,
    ahead: BTreeMap<Id, Held>,
    budget: Budget,
    paid: bool,
    told: usize,
    early: BTreeSet<usize>,
    recheck: usize,
    again: [VecDeque<usize>; 2],
    again_set: BTreeSet<usize>,
    again_at: [u64; 2],
    rest: u8,
}

fn id(claim: &Claim) -> Id {
    (claim.player.clone(), claim.key.clone())
}

impl Relay {
    pub fn new(hunt: Hunt, answer: Answer, organiser: SigningKey, limits: Limits) -> Self {
        Self {
            hunt,
            answer,
            organiser,
            budget: Budget::new(limits.posts_per_hour, 3600, limits.burst),
            limits,
            board: Board::default(),
            announced: false,
            announcing: false,
            finders: VecDeque::new(),
            lines: BTreeMap::new(),
            held: 0,
            turn: String::new(),
            ahead: BTreeMap::new(),
            paid: false,
            told: 0,
            early: BTreeSet::new(),
            recheck: 0,
            again: Default::default(),
            again_set: BTreeSet::new(),
            again_at: [0; 2],
            rest: 0,
        }
    }

    pub fn board(&self) -> &Board {
        &self.board
    }

    pub fn waiting(&self) -> usize {
        self.held + self.finders.len()
    }

    pub fn ahead(&self) -> usize {
        self.ahead.len()
    }

    fn wrong_posts(&self) -> usize {
        let ahead = self.ahead.values().filter(|h| !h.found).count();
        self.board.entries.len() - self.board.finders + ahead
    }

    pub fn hear(&mut self, bytes: &[u8]) -> Heard {
        let Some(claim) = self.hunt.judge(bytes).filter(|_| wire::is_compact(bytes)) else {
            return Heard::Invalid;
        };
        let id = id(&claim);
        if let Some(n) = self.board.index.get(&id) {
            let n = *n;
            self.retell(n);
            return Heard::Known;
        }
        if self.ahead.contains_key(&id) || self.finders.iter().any(|(held, _)| *held == id) {
            return Heard::Known;
        }
        if self.answer.wins(&claim) {
            let ahead = self.ahead.values().filter(|h| h.found).count();
            if self.board.finders + ahead + self.finders.len() >= self.limits.finders {
                return Heard::Refused("too many finders");
            }
            self.finders.push_back((id, bytes.to_vec()));
            return Heard::Queued;
        }
        let own = self.lines.get(&id.0).map_or(0, |line| {
            if line.iter().any(|(key, _)| *key == id.1) {
                usize::MAX
            } else {
                line.len()
            }
        });
        if own == usize::MAX {
            return Heard::Known;
        }
        let posted = self.board.wrong.get(&id.0).copied().unwrap_or(0);
        let ahead = self
            .ahead
            .iter()
            .filter(|((player, _), held)| *player == id.0 && !held.found)
            .count();
        if own + posted + ahead >= self.limits.per_player {
            return Heard::Refused("this player has used up their claims");
        }
        if self.wrong_posts() + self.held >= self.limits.posts {
            return Heard::Refused("the hunt has used up its posts");
        }
        if self.held >= self.limits.waiting && !self.make_room(own) {
            return Heard::Refused("the queue is full");
        }
        self.lines
            .entry(id.0)
            .or_default()
            .push_back((id.1, bytes.to_vec()));
        self.held += 1;
        Heard::Queued
    }

    fn make_room(&mut self, own: usize) -> bool {
        let longest = self.lines.iter().max_by_key(|(_, line)| line.len());
        let Some((player, line)) = longest else {
            return false;
        };
        if line.len() <= own + 1 {
            return false;
        }
        let player = player.clone();
        self.lines.get_mut(&player).and_then(VecDeque::pop_back);
        self.held -= 1;
        true
    }

    fn forget(&mut self, id: &Id) {
        self.ahead.remove(id);
        self.finders.retain(|(held, _)| held != id);
        if let Some(line) = self.lines.get_mut(&id.0) {
            let before = line.len();
            line.retain(|(key, _)| *key != id.1);
            self.held -= before - line.len();
            if line.is_empty() {
                self.lines.remove(&id.0);
            }
        }
    }

    pub fn next(&mut self, now: u64) -> Option<Post> {
        if !self.announced {
            return (!self.announcing).then(|| Post::Announcement(self.hunt.seal(&self.organiser)));
        }
        if self.ahead.len() < 2 * self.limits.ahead {
            if let Some((id, bytes)) = self.finders.front() {
                return Some(Post::Claim(id.clone(), bytes.clone()));
            }
        }
        if self.held == 0
            || self.ahead.len() >= self.limits.ahead
            || self.wrong_posts() >= self.limits.posts
        {
            return None;
        }
        self.paid = self.paid || self.budget.take(now, 0.0);
        if !self.paid {
            return None;
        }
        let after = (Excluded(self.turn.as_str()), Unbounded);
        let (player, line) = self
            .lines
            .range::<str, _>(after)
            .next()
            .or_else(|| self.lines.iter().next())?;
        let (key, bytes) = line.front()?;
        Some(Post::Claim((player.clone(), key.clone()), bytes.clone()))
    }

    pub fn sent(&mut self, post: Post) {
        match post {
            Post::Announcement(_) => self.announcing = true,
            Post::Claim(id, bytes) => {
                self.forget(&id);
                let found = id.1 == self.answer.key;
                if !found {
                    self.paid = false;
                    self.turn.clone_from(&id.0);
                }
                self.ahead.insert(id, Held { found, bytes });
            }
        }
    }

    fn is_announcement(&self, bytes: &[u8]) -> bool {
        Hunt::open(bytes, &wire::public_hex(&self.organiser)).as_ref() == Some(&self.hunt)
    }

    pub fn repeat(&mut self, bytes: &[u8]) {
        if let Some(n) = self
            .hunt
            .judge(bytes)
            .and_then(|claim| self.board.index.get(&id(&claim)).copied())
        {
            self.retell(n);
        }
    }

    pub fn finalized(&mut self, bytes: &[u8]) -> Option<&Entry> {
        if self.is_announcement(bytes) {
            self.announced = true;
            return None;
        }
        let claim = self.hunt.judge(bytes).filter(|_| wire::is_compact(bytes))?;
        self.forget(&id(&claim));
        let found = self.answer.wins(&claim);
        self.board.add(claim, found)?;
        let n = self.board.entries.len() - 1;
        if n < self.recheck && (found || n + RECHECK >= self.recheck) {
            self.retell(n);
        }
        self.board.entries.last()
    }

    pub fn view<'a>(&mut self, unfinalized: impl IntoIterator<Item = &'a [u8]>) {
        self.told = self.told.min(self.board.entries.len());
        self.announcing = false;
        let mut before = std::mem::take(&mut self.ahead);
        for bytes in unfinalized {
            if !self.announced && self.is_announcement(bytes) {
                self.announcing = true;
            } else if let Some(claim) = self.hunt.judge(bytes) {
                let id = id(&claim);
                if !self.board.index.contains_key(&id) {
                    before.remove(&id);
                    self.forget(&id);
                    let held = Held {
                        found: self.answer.wins(&claim),
                        bytes: bytes.to_vec(),
                    };
                    self.ahead.insert(id, held);
                }
            }
        }
        for (id, held) in before {
            if held.found {
                self.finders.push_front((id, held.bytes));
            } else {
                self.held += 1;
                self.lines
                    .entry(id.0)
                    .or_default()
                    .push_front((id.1, held.bytes));
            }
        }
    }

    pub fn verdict(&self, now: u64) -> Option<(usize, Vec<u8>)> {
        let entries = &self.board.entries;
        let repeat = |found: bool| {
            let first = self.again[usize::from(found)].front().copied();
            first.filter(|_| now >= self.again_at[usize::from(found)])
        };
        let n = (self.told..entries.len())
            .find(|n| entries[*n].found && !self.early.contains(n))
            .or_else(|| repeat(true).filter(|_| self.rest == 0))
            .or_else(|| (self.told < entries.len()).then_some(self.told))
            .or_else(|| repeat(true))
            .or_else(|| repeat(false))?;
        let Entry {
            claim,
            found,
            place,
        } = &entries[n];
        let body = Body::Verdict {
            world: self.hunt.world.clone(),
            hunt: self.hunt.treasure.clone(),
            player: claim.player.clone(),
            key: claim.key.clone(),
            found: *found,
            place: *place,
            salt: if *found {
                self.answer.salt.clone()
            } else {
                String::new()
            },
        };
        Some((n, wire::seal(&self.organiser, &body)))
    }

    pub fn told(&mut self, n: usize, now: u64) {
        if n >= self.told && self.early.insert(n) {
            if !self.board.entries[n].found {
                self.rest = self.rest.saturating_sub(1);
            }
            while self.early.remove(&self.told) {
                self.told += 1;
            }
        } else if self.again_set.remove(&n) {
            let found = usize::from(self.board.entries[n].found);
            self.again[found].retain(|again| *again != n);
            self.again_at[found] = now + REPEAT_MS;
            if found == 1 {
                self.rest = WINNER_REST;
            }
        }
    }

    pub fn retell(&mut self, n: usize) {
        if (n < self.told || self.early.contains(&n)) && self.again_set.insert(n) {
            self.again[usize::from(self.board.entries[n].found)].push_back(n);
        }
    }

    pub fn save(&self) -> Value {
        let finders = self.finders.iter().map(|(_, bytes)| bytes);
        let ahead = self.ahead.values().map(|held| &held.bytes);
        let lines = self.lines.values().flatten().map(|(_, bytes)| bytes);
        let waiting: Vec<_> = finders
            .chain(ahead)
            .chain(lines)
            .map(|bytes| String::from_utf8_lossy(bytes))
            .collect();
        json!({"treasure": self.hunt.treasure, "told": self.told, "budget": self.budget.state(), "waiting": waiting})
    }

    pub fn restore(&mut self, saved: &Value) -> Result<(), &'static str> {
        if saved["treasure"] != self.hunt.treasure.as_str() {
            return Err("the saved state belongs to another hunt");
        }
        let told = saved["told"].as_u64().ok_or("the saved state is damaged")?;
        self.told = usize::try_from(told).map_err(|_| "the saved state is damaged")?;
        self.recheck = self.told;
        if let Ok((tokens, at_ms)) = serde_json::from_value(saved["budget"].clone()) {
            self.budget.resume(tokens, at_ms);
        }
        let waiting = std::mem::replace(&mut self.limits.waiting, usize::MAX);
        for claim in saved["waiting"].as_array().into_iter().flatten() {
            self.hear(claim.as_str().unwrap_or_default().as_bytes());
        }
        self.limits.waiting = waiting;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hunt;
    use crate::wire::PowParams;

    const TREASURE: [u8; 32] = [7; 32];

    fn key(n: u32) -> SigningKey {
        let mut seed = [1; 32];
        seed[..4].copy_from_slice(&n.to_le_bytes());
        SigningKey::from_bytes(&seed)
    }

    fn result(n: u32) -> [u8; 32] {
        let mut result = [0; 32];
        result[..4].copy_from_slice(&n.to_le_bytes());
        result
    }

    fn answer() -> Answer {
        Answer {
            salt: "5a".repeat(32),
            key: wire::public_hex(&hunt::item_key(&TREASURE)),
        }
    }

    fn hunt() -> Hunt {
        Hunt {
            world: "w".into(),
            seed: "s".into(),
            pow: PowParams {
                mem_kib: 64,
                steps: 1,
            },
            treasure: answer().commitment(),
            hints: vec![],
        }
    }

    fn wrong(player: u32, item: u32) -> Vec<u8> {
        hunt().claim(&key(player), &result(item))
    }

    fn right(player: u32) -> Vec<u8> {
        hunt().claim(&key(player), &TREASURE)
    }

    fn relay(limits: Limits) -> Relay {
        let mut relay = Relay::new(hunt(), answer(), key(0), limits);
        assert!(relay.finalized(&hunt().seal(&key(0))).is_none());
        relay
    }

    fn drain(relay: &mut Relay, now: u64) -> Vec<Vec<u8>> {
        let mut sent = Vec::new();
        while let Some(post) = relay.next(now) {
            sent.push(post.bytes().to_vec());
            relay.sent(post);
        }
        sent
    }

    fn verdicts(relay: &mut Relay, now: u64) -> Vec<(String, bool, u32)> {
        let mut told = Vec::new();
        while let Some((n, bytes)) = relay.verdict(now) {
            relay.told(n, now);
            let (signer, body) = wire::open(&bytes).unwrap();
            assert_eq!(signer, wire::public_hex(&key(0)));
            let Body::Verdict {
                player,
                found,
                place,
                ..
            } = body
            else {
                panic!("not a verdict");
            };
            told.push((player, found, place));
        }
        told
    }

    fn name(player: u32) -> String {
        wire::public_hex(&key(player))
    }

    #[test]
    fn the_announcement_is_posted_once_and_before_any_claim() {
        let mut relay = Relay::new(hunt(), answer(), key(0), Limits::default());
        relay.hear(&right(1));
        let first = relay.next(0).unwrap();
        assert_eq!(first, Post::Announcement(hunt().seal(&key(0))));
        relay.sent(first.clone());
        assert_eq!(relay.next(0), None);
        relay.view([]);
        assert_eq!(relay.next(0), Some(first.clone()));
        relay.view([first.bytes()]);
        assert_eq!(relay.next(0), None);
        relay.finalized(first.bytes());
        assert_eq!(drain(&mut relay, 0), [right(1)]);
    }

    #[test]
    fn only_claims_of_this_hunt_count_and_the_announcement_is_not_posted_twice() {
        let mut relay = Relay::new(hunt(), answer(), key(0), Limits::default());
        for bytes in [
            b"noise".to_vec(),
            hunt().seal(&key(5)),
            Hunt { world: "v".into(), ..hunt() }.claim(&key(1), &TREASURE),
        ] {
            assert!(relay.finalized(&bytes).is_none());
        }
        assert!(relay.board().entries().is_empty());
        assert!(matches!(relay.next(0), Some(Post::Announcement(_))));
        relay.finalized(&hunt().seal(&key(0)));
        assert_eq!(relay.next(0), None);
    }

    #[test]
    fn only_a_winning_verdict_carries_the_salt_and_repeat_never_queues() {
        let mut relay = relay(Limits::default());
        relay.repeat(&wrong(1, 1));
        assert_eq!(relay.waiting(), 0);
        relay.finalized(&wrong(1, 1));
        relay.finalized(&right(2));
        let salts: Vec<_> = (0..2)
            .map(|_| {
                let (n, bytes) = relay.verdict(0).unwrap();
                relay.told(n, 0);
                match wire::open(&bytes).unwrap().1 {
                    Body::Verdict { found, salt, .. } => (found, salt),
                    other => panic!("{other:?}"),
                }
            })
            .collect();
        assert_eq!(salts, [(true, answer().salt), (false, String::new())]);
        assert_eq!(relay.verdict(10_000), None);
        relay.repeat(&right(2));
        assert_eq!(relay.verdict(10_000).unwrap().0, 1);
    }

    #[test]
    fn a_verdict_needs_a_finalized_post() {
        let mut relay = relay(Limits::default());
        assert_eq!(relay.hear(&wrong(1, 1)), Heard::Queued);
        assert_eq!(relay.hear(&wrong(1, 1)), Heard::Known);
        assert_eq!(drain(&mut relay, 0), [wrong(1, 1)]);
        relay.view([wrong(1, 1).as_slice()]);
        assert_eq!(relay.verdict(0), None);
        relay.finalized(&wrong(1, 1));
        assert_eq!(verdicts(&mut relay, 0), [(name(1), false, 1)]);
        assert_eq!(relay.hear(&wrong(1, 1)), Heard::Known);
        assert_eq!(drain(&mut relay, 0), Vec::<Vec<u8>>::new());
    }

    #[test]
    fn the_first_finder_is_the_first_in_the_channel_not_the_first_to_arrive() {
        let mut relay = relay(Limits::default());
        relay.hear(&right(1));
        relay.hear(&right(2));
        for bytes in [wrong(3, 1), right(2), right(2), wrong(3, 2), right(1)] {
            relay.finalized(&bytes);
        }
        assert_eq!(
            verdicts(&mut relay, 0),
            [
                (name(2), true, 1),
                (name(1), true, 2),
                (name(3), false, 1),
                (name(3), false, 3)
            ]
        );
        assert_eq!(relay.next(0), None);
    }

    #[test]
    fn forged_foreign_and_padded_claims_are_dropped() {
        let mut relay = relay(Limits::default());
        let (_, body) = wire::open(&right(1)).unwrap();
        let mut padded = right(1);
        padded.push(b' ');
        for bytes in [
            wire::seal(&key(2), &body),
            Hunt { world: "v".into(), ..hunt() }.claim(&key(1), &TREASURE),
            padded,
            b"{}".to_vec(),
        ] {
            assert_eq!(relay.hear(&bytes), Heard::Invalid);
        }
        assert_eq!(relay.waiting(), 0);
    }

    #[test]
    fn a_burst_of_every_item_is_posted_in_full() {
        let mut relay = relay(Limits::default());
        for item in 0..217 {
            assert_eq!(relay.hear(&wrong(1, item)), Heard::Queued);
        }
        assert_eq!(drain(&mut relay, 0).len(), 217);
    }

    #[test]
    fn a_winning_claim_overtakes_spam_and_ignores_every_limit_on_wrong_claims() {
        let limits = Limits {
            per_player: 4,
            waiting: 20,
            posts: 40,
            posts_per_hour: 1,
            burst: 1,
            ..Limits::default()
        };
        let mut relay = relay(limits);
        for player in 1..30 {
            for item in 0..6 {
                relay.hear(&wrong(player, item));
            }
        }
        assert_eq!(relay.waiting(), 20);
        assert_eq!(drain(&mut relay, 0).len(), 1);
        assert_eq!(relay.hear(&right(1)), Heard::Queued);
        assert_eq!(drain(&mut relay, 0), [right(1)]);
    }

    #[test]
    fn a_full_queue_is_shared_and_players_take_turns() {
        let limits = Limits {
            waiting: 100,
            ..Limits::default()
        };
        let mut relay = relay(limits);
        for item in 0..200 {
            relay.hear(&wrong(1, item));
        }
        for item in 0..50 {
            assert_eq!(relay.hear(&wrong(2, item)), Heard::Queued);
        }
        assert_eq!(
            relay.hear(&wrong(2, 60)),
            Heard::Refused("the queue is full")
        );
        assert_eq!(relay.waiting(), 100);
        let first: BTreeSet<Vec<u8>> = drain(&mut relay, 0).into_iter().take(4).collect();
        let fair = [wrong(1, 0), wrong(1, 1), wrong(2, 0), wrong(2, 1)];
        assert_eq!(first, BTreeSet::from(fair));
    }

    #[test]
    fn wrong_posts_are_paced_and_capped() {
        let limits = Limits {
            posts: 5,
            posts_per_hour: 3600,
            burst: 2,
            ..Limits::default()
        };
        let mut relay = relay(limits);
        for item in 0..10 {
            relay.hear(&wrong(1, item));
        }
        assert_eq!(relay.waiting(), 5);
        assert_eq!(drain(&mut relay, 0).len(), 2);
        assert_eq!(drain(&mut relay, 1000).len(), 1);
        assert_eq!(drain(&mut relay, 100_000).len(), 2);
        assert_eq!(
            relay.hear(&wrong(2, 1)),
            Heard::Refused("the hunt has used up its posts")
        );
        assert_eq!(relay.hear(&right(2)), Heard::Queued);
    }

    #[test]
    fn a_failed_post_does_not_use_up_the_budget() {
        let limits = Limits {
            posts_per_hour: 1,
            burst: 1,
            ..Limits::default()
        };
        let mut relay = relay(limits);
        relay.hear(&wrong(1, 1));
        let post = relay.next(0);
        assert!(post.is_some());
        assert_eq!(relay.next(0), post);
    }

    #[test]
    fn a_post_that_leaves_the_channel_is_posted_again() {
        let mut relay = relay(Limits::default());
        relay.hear(&wrong(1, 1));
        relay.hear(&right(2));
        assert_eq!(drain(&mut relay, 0).len(), 2);
        relay.view([right(2).as_slice()]);
        assert_eq!((relay.waiting(), relay.ahead()), (1, 1));
        assert_eq!(drain(&mut relay, 0), [wrong(1, 1)]);
    }

    #[test]
    fn a_restart_keeps_the_queue_repeats_verdicts_and_does_not_repost() {
        let mut old = relay(Limits::default());
        for bytes in [wrong(1, 1), wrong(1, 2), right(2), wrong(3, 3), wrong(4, 4)] {
            old.hear(&bytes);
        }
        let sent = drain(&mut old, 0);
        old.finalized(&sent[0]);
        assert_eq!(verdicts(&mut old, 0).len(), 1);
        old.finalized(&sent[1]);
        old.hear(&wrong(5, 5));
        let saved = serde_json::from_str(&old.save().to_string()).unwrap();

        let mut new = Relay::new(hunt(), answer(), key(0), Limits::default());
        new.restore(&saved).unwrap();
        new.finalized(&hunt().seal(&key(0)));
        for bytes in &sent[..3] {
            new.finalized(bytes);
        }
        new.view([sent[3].as_slice()]);
        assert_eq!(verdicts(&mut new, 0).len(), 3);
        let rest = BTreeSet::from([sent[4].clone(), wrong(5, 5)]);
        assert_eq!(BTreeSet::from_iter(drain(&mut new, 0)), rest);
    }

    #[test]
    fn asking_again_repeats_a_verdict_at_a_limited_pace() {
        let mut relay = relay(Limits::default());
        for item in 0..3 {
            relay.finalized(&wrong(1, item));
        }
        assert_eq!(verdicts(&mut relay, 0).len(), 3);
        for _ in 0..5 {
            relay.hear(&wrong(1, 1));
            relay.hear(&wrong(1, 2));
        }
        assert_eq!(verdicts(&mut relay, 0), [(name(1), false, 2)]);
        assert_eq!(verdicts(&mut relay, 1999), []);
        assert_eq!(verdicts(&mut relay, 2000), [(name(1), false, 3)]);
        assert_eq!(verdicts(&mut relay, 9000), []);
    }

    #[test]
    fn a_lost_chain_does_not_silence_new_verdicts() {
        let mut relay = Relay::new(hunt(), answer(), key(0), Limits::default());
        let saved = json!({"treasure": hunt().treasure, "told": 50, "waiting": []});
        relay.restore(&saved).unwrap();
        assert!(relay.finalized(&hunt().seal(&key(0))).is_none());
        relay.view([]);
        relay.finalized(&right(1));
        assert_eq!(verdicts(&mut relay, 0), [(name(1), true, 1)]);
    }

    #[test]
    fn a_restart_keeps_the_queue_the_budget_and_repeats_verdicts() {
        let limits = Limits {
            waiting: 4,
            ahead: 2,
            burst: 2,
            posts_per_hour: 1,
            ..Limits::default()
        };
        let mut first = relay(limits.clone());
        for n in 1..=4 {
            first.hear(&wrong(n, n));
        }
        let posted = drain(&mut first, 1_000_000_000);
        assert_eq!(posted.len(), 2);
        for n in 5..=6 {
            assert_eq!(first.hear(&wrong(n, n)), Heard::Queued);
        }
        first.finalized(&posted[0]).unwrap();
        first.told(0, 1_000_000_000);
        let mut again = relay(limits);
        again.restore(&first.save()).unwrap();
        assert_eq!(again.waiting(), 5);
        again.finalized(&posted[0]).unwrap();
        assert_eq!(again.verdict(1_000_000_000).unwrap().0, 0);
        assert_eq!(drain(&mut again, 1_000_000_001).len(), 0);
    }

    fn order(relay: &mut Relay, now: u64) -> Vec<usize> {
        let mut order = Vec::new();
        while let Some((n, _)) = relay.verdict(now) {
            relay.told(n, now);
            order.push(n);
        }
        order
    }

    #[test]
    fn winning_verdicts_come_before_older_junk_and_each_verdict_is_sent_once() {
        let mut relay = relay(Limits::default());
        for bytes in [wrong(1, 1), wrong(1, 2), right(2), wrong(1, 3), right(3)] {
            relay.finalized(&bytes);
        }
        assert_eq!(order(&mut relay, 0), [2, 4, 0, 1, 3]);
        relay.finalized(&wrong(1, 4));
        assert_eq!(order(&mut relay, 100_000), [5]);
        assert_eq!(relay.save()["told"], 6);
    }

    #[test]
    fn a_winner_finalized_during_a_send_is_next_and_the_send_still_counts() {
        let mut relay = relay(Limits::default());
        for item in 0..3 {
            relay.finalized(&wrong(1, item));
        }
        let (sending, _) = relay.verdict(0).unwrap();
        assert_eq!(sending, 0);
        relay.finalized(&right(2));
        relay.told(sending, 0);
        assert_eq!(order(&mut relay, 0), [3, 1, 2]);
        assert_eq!(relay.verdict(100_000), None);
    }

    #[test]
    fn a_lost_winning_verdict_overtakes_junk_but_replays_stay_paced() {
        let mut relay = relay(Limits::default());
        for item in 0..5 {
            relay.finalized(&wrong(1, item));
        }
        relay.finalized(&right(2));
        let mut sent = Vec::new();
        for now in [0, 0, 1000, 1999, 2000, 2000] {
            let (n, _) = relay.verdict(now).unwrap();
            relay.told(n, now);
            relay.retell(5);
            relay.hear(&right(2));
            sent.push(n);
        }
        assert_eq!(sent, [5, 5, 0, 1, 2, 3]);
        assert_eq!(order(&mut relay, 2000), [5, 4]);
        assert_eq!(relay.verdict(100_000), None);
    }

    #[test]
    fn replays_of_a_winner_take_at_most_one_send_in_five_from_new_verdicts() {
        let mut relay = relay(Limits::default());
        relay.finalized(&right(2));
        assert_eq!(order(&mut relay, 0), [0]);
        for item in 0..10 {
            relay.finalized(&wrong(1, item));
        }
        let mut sent = Vec::new();
        for step in 1..=13 {
            relay.hear(&right(2));
            let (n, _) = relay.verdict(step * REPEAT_MS).unwrap();
            relay.told(n, step * REPEAT_MS);
            sent.push(n);
        }
        assert_eq!(sent, [0, 1, 2, 3, 4, 0, 5, 6, 7, 8, 0, 9, 10]);
    }

    #[test]
    fn a_new_winner_comes_before_the_repeat_of_an_older_one() {
        let mut relay = relay(Limits::default());
        relay.finalized(&right(2));
        assert_eq!(order(&mut relay, 0), [0]);
        relay.hear(&right(2));
        relay.finalized(&right(3));
        assert_eq!(order(&mut relay, 0), [1, 0]);
    }

    #[test]
    fn replays_of_a_winner_do_not_hold_back_the_repeat_of_another_verdict() {
        let mut relay = relay(Limits::default());
        relay.finalized(&wrong(1, 1));
        relay.finalized(&right(2));
        assert_eq!(order(&mut relay, 0), [1, 0]);
        relay.hear(&right(2));
        relay.hear(&wrong(1, 1));
        let (n, _) = relay.verdict(0).unwrap();
        assert_eq!(n, 1);
        relay.told(n, 0);
        relay.hear(&right(2));
        assert_eq!(order(&mut relay, 1999), [0]);
    }

    #[test]
    fn a_state_file_of_the_old_order_loads_and_is_written_the_same() {
        let waiting = serde_json::to_string(&String::from_utf8(wrong(5, 5)).unwrap()).unwrap();
        let text = format!(
            r#"{{"budget":[256.0,0],"told":2,"treasure":"{}","waiting":[{waiting}]}}"#,
            hunt().treasure
        );
        let mut relay = Relay::new(hunt(), answer(), key(0), Limits::default());
        relay.restore(&serde_json::from_str(&text).unwrap()).unwrap();
        assert_eq!(relay.save().to_string(), text);
        relay.finalized(&hunt().seal(&key(0)));
        for bytes in [wrong(1, 1), right(2), wrong(1, 2), wrong(1, 3), right(3)] {
            relay.finalized(&bytes);
        }
        assert_eq!(order(&mut relay, 0), [4, 1, 2, 3, 0]);
        assert_eq!(drain(&mut relay, 0), [wrong(5, 5)]);
    }

    #[test]
    fn a_restart_before_the_count_reaches_an_early_winner_only_repeats_that_winner() {
        let claims = [wrong(1, 1), wrong(1, 2), wrong(1, 3), right(2), wrong(1, 4)];
        let mut old = relay(Limits::default());
        for bytes in &claims {
            old.finalized(bytes);
        }
        for expected in [3, 0] {
            let (n, _) = old.verdict(0).unwrap();
            assert_eq!(n, expected);
            old.told(n, 0);
        }
        let saved = old.save();
        assert_eq!(saved["told"], 1);
        assert_eq!(order(&mut old, 0), [1, 2, 4]);

        let mut new = Relay::new(hunt(), answer(), key(0), Limits::default());
        new.restore(&saved).unwrap();
        new.finalized(&hunt().seal(&key(0)));
        for bytes in &claims {
            new.finalized(bytes);
        }
        assert_eq!(order(&mut new, 0), [3, 1, 2, 4, 0]);
        assert_eq!(new.save()["told"], 5);
        assert_eq!(new.verdict(100_000), None);
    }

    #[test]
    fn after_a_restart_winners_far_below_the_saved_count_are_repeated_and_other_old_ones_are_not() {
        let mut relay = relay(Limits::default());
        let saved = json!({"treasure": hunt().treasure, "told": 5000, "waiting": []});
        relay.restore(&saved).unwrap();
        relay.finalized(&wrong(1, 1));
        relay.finalized(&right(2));
        assert_eq!(order(&mut relay, 0), [1]);
        relay.hear(&wrong(1, 1));
        assert_eq!(order(&mut relay, 0), [0]);
    }
}
