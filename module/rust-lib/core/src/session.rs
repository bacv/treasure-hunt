use crate::hunt::{self, Answer, Hunt};
use crate::lan::{self, Lan};
use crate::pay::{Call, Event, Payer};
use crate::room::{Budget, Heard, Room, Sample, EXTRA_MAX, FEED_MIN_MS, STEP_MS};
use crate::wire::{self, Body};
use ed25519_dalek::SigningKey;
use serde_json::{json, Value};
use std::collections::btree_map::Entry;
use std::collections::{BTreeMap, BTreeSet, VecDeque};
use std::net::{SocketAddr, UdpSocket};
use std::path::{Path, PathBuf};
use std::sync::mpsc::Sender;
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};

const HASHES_KEEP: usize = 1024;
const NOTICES: usize = 256;
const RESEND_MS: u64 = 20 * 60_000;
const RESEND_MAX_MS: u64 = 16 * RESEND_MS;
const RESEND_CHECK_MS: u64 = 60_000;
const REFUSED_MS: u64 = 5_000;
const ANSWER_MS: u64 = 60_000;
const NO_RECORD: &str = "This game has no record of paying for it.";
const PAY_EVERY: std::time::Duration = std::time::Duration::from_secs(3);
const STEP_SLACK_MS: u64 = 30;
const STILL_MS: u64 = 500;
const NEAR_REPEAT: u8 = 3;
const NEAR_EXTRA: usize = 800;
const NEAR_TICK_MS: u64 = 100;

enum Order {
    Quote,
    Claim(String, Vec<u8>),
}

pub struct Packet {
    pub topic: String,
    pub bytes: Vec<u8>,
}

#[derive(Default)]
struct Work {
    queue: VecDeque<String>,
    done: BTreeMap<String, [u8; 32]>,
    closed: bool,
}

struct Posted {
    key: String,
    next: u64,
    pause: u64,
}

struct Inner {
    room: Room,
    hunt: Hunt,
    organiser: String,
    game: Option<Sender<Value>>,
    pending: Vec<Sample>,
    stamps: Vec<u64>,
    stamp: u64,
    anchor: u64,
    floating: bool,
    extra: Vec<(u64, Value)>,
    mark: u64,
    fresh: VecDeque<(u64, Value, u8)>,
    shown: Option<(Sample, u64)>,
    lan: Option<(Lan, Arc<UdpSocket>)>,
    known: BTreeSet<String>,
    posted: BTreeMap<String, Posted>,
    hashes: VecDeque<(String, Packet)>,
    resend_at: u64,
    judged: BTreeMap<String, bool>,
    verdicts: BTreeMap<String, Value>,
    link: String,
    payer: Option<Sender<Order>>,
    settled: BTreeSet<String>,
    unsent: BTreeSet<String>,
}

pub struct Session {
    inner: Mutex<Inner>,
    work: Mutex<Work>,
    wake: Condvar,
    saving: Mutex<()>,
    network: Sender<Packet>,
    store: PathBuf,
}

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

pub fn open_hunt(text: &str) -> Option<(Hunt, String)> {
    let file: Value = serde_json::from_str(text).ok()?;
    let organiser = file["organiser"].as_str()?.to_owned();
    let hunt = Hunt::open(file["announcement"].as_str()?.as_bytes(), &organiser)?;
    Some((hunt, organiser))
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(|e| e.into_inner())
}

pub(crate) fn write_private(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    use std::io::Write;
    use std::os::unix::fs::OpenOptionsExt;
    let fresh = path.with_extension("new");
    let mut file = std::fs::OpenOptions::new()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&fresh)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    std::fs::rename(fresh, path)?;
    if let Some(Ok(folder)) = path.parent().map(std::fs::File::open) {
        let _ = folder.sync_all();
    }
    Ok(())
}

pub fn player_key(dir: &Path) -> std::io::Result<SigningKey> {
    let path = dir.join("player.key");
    if let Ok(seed) = std::fs::read(&path) {
        let seed: [u8; 32] = seed
            .try_into()
            .map_err(|_| std::io::Error::other("player.key is damaged"))?;
        return Ok(SigningKey::from_bytes(&seed));
    }
    let mut seed = [0u8; 32];
    std::io::Read::read_exact(&mut std::fs::File::open("/dev/urandom")?, &mut seed)?;
    std::fs::create_dir_all(dir)?;
    write_private(&path, &seed)?;
    Ok(SigningKey::from_bytes(&seed))
}

impl Posted {
    fn new(result: &[u8; 32], next: u64) -> Self {
        Self {
            key: wire::public_hex(&hunt::item_key(result)),
            next,
            pause: RESEND_MS,
        }
    }
}

fn pack(extra: &[(u64, Value)]) -> (String, usize) {
    let mut out = String::new();
    let mut used = 0;
    for (_, one) in extra {
        let text = one.to_string();
        if out.len() + text.len() + 3 > EXTRA_MAX {
            if used == 0 {
                used = 1;
            }
            break;
        }
        out.push(if used == 0 { '[' } else { ',' });
        out.push_str(&text);
        used += 1;
    }
    if !out.is_empty() {
        out.push(']');
    }
    (out, used)
}

impl Session {
    pub fn start(
        hunt: Hunt,
        organiser: String,
        name: &str,
        store: &Path,
        network: Sender<Packet>,
    ) -> std::io::Result<Arc<Self>> {
        let key = player_key(store)?;
        let store = store.join(format!("{}.json", hunt.world));
        let saved: Value = std::fs::read(&store)
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        let mut done = BTreeMap::new();
        if saved["treasure"] == hunt.treasure.as_str() {
            for (item, result) in saved["done"].as_object().into_iter().flatten() {
                let result = result.as_str().and_then(|r| hex::decode(r).ok());
                if let Some(result) = result.and_then(|r| <[u8; 32]>::try_from(r).ok()) {
                    done.insert(item.clone(), result);
                }
            }
        }
        let posted = saved["sent"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .filter_map(|item| Some((item.to_owned(), Posted::new(done.get(item)?, 0))))
            .collect();
        let judged = saved["judged"]
            .as_object()
            .into_iter()
            .flatten()
            .filter(|(item, _)| done.contains_key(*item))
            .filter_map(|(item, found)| Some((item.clone(), found.as_bool()?)))
            .collect();
        let name = saved["name"].as_str().unwrap_or(name).to_owned();
        let room = Room::new(&hunt.world, &name, key, Budget::new(600, 600, 20));
        let session = Arc::new(Self {
            inner: Mutex::new(Inner {
                room,
                hunt,
                organiser,
                game: None,
                pending: Vec::new(),
                stamps: Vec::new(),
                stamp: 0,
                anchor: 0,
                floating: false,
                extra: Vec::new(),
                mark: now_ms() << 10,
                fresh: VecDeque::new(),
                shown: None,
                lan: None,
                known: BTreeSet::new(),
                posted,
                hashes: VecDeque::new(),
                resend_at: 0,
                judged,
                verdicts: BTreeMap::new(),
                link: "offline".to_owned(),
                payer: None,
                settled: BTreeSet::new(),
                unsent: BTreeSet::new(),
            }),
            work: Mutex::new(Work {
                done,
                ..Work::default()
            }),
            wake: Condvar::new(),
            saving: Mutex::new(()),
            network,
            store,
        });
        let worker = Arc::clone(&session);
        std::thread::Builder::new()
            .name("item-work".into())
            .spawn(move || worker.run_work())?;
        let clock = Arc::downgrade(&session);
        std::thread::Builder::new()
            .name("claim-resend".into())
            .spawn(move || loop {
                std::thread::sleep(std::time::Duration::from_secs(1));
                let Some(session) = clock.upgrade() else {
                    return;
                };
                if lock(&session.work).closed {
                    return;
                }
                session.resend(now_ms());
            })?;
        Ok(session)
    }

    pub fn topics(&self) -> Vec<String> {
        let world = lock(&self.inner).room.world.clone();
        ["chat", "move", "claims", "board"]
            .iter()
            .map(|kind| wire::topic(&world, kind))
            .collect()
    }

    pub fn attach(&self, game: Sender<Value>) {
        let done: Vec<Value> = {
            let mut inner = lock(&self.inner);
            inner.game = Some(game);
            inner.known.clear();
            inner.room.feed_ms = STEP_MS;
            if let Some((lan, _)) = &mut inner.lan {
                lan.wake(true);
            }
            let work = lock(&self.work);
            work.done
                .keys()
                .map(|item| json!({"item": item, "state": inner.state(item)}))
                .collect()
        };
        let mut inner = lock(&self.inner);
        inner.tell(json!({
            "t": "welcome", "me": inner.room.me(), "name": inner.room.name, "world": inner.hunt.world,
            "hints": inner.hunt.hints, "done": done, "link": inner.link,
        }));
        let mut verdicts: Vec<&Value> = inner.verdicts.values().collect();
        verdicts.sort_by_key(|verdict| verdict["place"].as_u64());
        for verdict in verdicts {
            inner.tell(verdict.clone());
        }
        for line in inner.room.chat() {
            inner.tell(json!({"t": "chat", "id": line.from, "who": line.name, "text": line.text, "old": true}));
        }
        let unsent = std::mem::take(&mut inner.unsent);
        for item in unsent.iter().filter(|item| inner.state(item) == "worked") {
            inner.tell(json!({"t": "unsent", "item": item, "why": NO_RECORD}));
        }
        drop(inner);
        if !unsent.is_empty() {
            self.save();
        }
    }

    pub fn detach(&self) {
        let mut inner = lock(&self.inner);
        inner.game = None;
        inner.pending.clear();
        inner.stamps.clear();
        inner.fresh.clear();
        let now = now_ms();
        let seq = inner.room.next_seq(now);
        if let Some((lan, socket)) = &mut inner.lan {
            for (to, bytes) in lan.bye(seq, now) {
                let _ = socket.send_to(&bytes, to);
            }
            lan.wake(false);
        }
        let bytes = inner.room.leave(now);
        self.send(&inner, "move", bytes);
    }

    pub fn nearby(self: &Arc<Self>, config: lan::Config) -> std::io::Result<()> {
        let socket = Arc::new(lan::open(&config)?);
        let mut sid = [0u8; 8];
        std::io::Read::read_exact(&mut std::fs::File::open("/dev/urandom")?, &mut sid)?;
        {
            let mut inner = lock(&self.inner);
            let key = inner.room.key.clone();
            let mut lan = Lan::new(
                key,
                &inner.room.world,
                u64::from_le_bytes(sid),
                config.loopback,
            );
            lan.wake(inner.game.is_some());
            inner.lan = Some((lan, Arc::clone(&socket)));
        }
        let session = Arc::downgrade(self);
        std::thread::Builder::new()
            .name("nearby".into())
            .spawn(move || {
                let mut buffer = [0u8; 2048];
                let mut ticked = 0;
                loop {
                    let got = socket.recv_from(&mut buffer);
                    let Some(session) = session.upgrade() else {
                        return;
                    };
                    if lock(&session.work).closed {
                        return;
                    }
                    let now = now_ms();
                    match got {
                        Ok((size, from)) => session.neighbour_said(from, &buffer[..size], now),
                        Err(error) => {
                            use std::io::ErrorKind::{TimedOut, WouldBlock};
                            if !matches!(error.kind(), TimedOut | WouldBlock) {
                                std::thread::sleep(std::time::Duration::from_millis(NEAR_TICK_MS));
                            }
                        }
                    }
                    if now.saturating_sub(ticked) >= NEAR_TICK_MS {
                        ticked = now;
                        session.tick_nearby(&config, now);
                    }
                }
            })?;
        Ok(())
    }

    fn tick_nearby(&self, config: &lan::Config, now: u64) {
        let hello = {
            let mut inner = lock(&self.inner);
            let Some((lan, socket)) = &mut inner.lan else {
                return;
            };
            let (hello, out) = lan.tick(now);
            for (to, bytes) in out {
                let _ = socket.send_to(&bytes, to);
            }
            hello.then(|| (lan.hello(), Arc::clone(socket)))
        };
        let Some((bytes, socket)) = hello else {
            return;
        };
        for to in &config.hello {
            let first = SocketAddr::from((*to, config.bind.port()));
            let ours = lan::source(first).is_some_and(|ip| lan::near(ip, config.loopback));
            if *to == lan::GROUP {
                lan::listen(&socket, ours);
            }
            for port in config.ports().filter(|_| ours) {
                let _ = socket.send_to(&bytes, (*to, port));
            }
        }
    }

    fn neighbour_said(&self, from: SocketAddr, bytes: &[u8], now: u64) {
        let mut inner = lock(&self.inner);
        let Some((lan, socket)) = &mut inner.lan else {
            return;
        };
        let (out, event) = lan.hear(from, bytes, now);
        for (to, bytes) in out {
            let _ = socket.send_to(&bytes, to);
        }
        let heard = match event {
            Some(lan::Event::Pos {
                id,
                name,
                seq,
                time,
                at,
                extra,
            }) => inner
                .room
                .receive_direct(&id, &name, seq, (at, time), extra, now),
            Some(lan::Event::Bye { id, seq }) => inner.room.left_direct(&id, seq, now),
            None => return,
        };
        inner.hear(heard, true);
    }

    pub fn close(&self) {
        lock(&self.work).closed = true;
        self.wake.notify_all();
    }

    pub fn link(&self, state: &str) {
        let mut inner = lock(&self.inner);
        if inner.link != state {
            inner.link = state.to_owned();
            inner.tell(json!({"t": "link", "state": state}));
        }
    }

    pub fn summary(&self) -> Value {
        let done = lock(&self.work).done.len();
        let mut inner = lock(&self.inner);
        let now = now_ms();
        let peers = inner.room.peers(now).len();
        let near = inner.lan.as_ref().map_or(0, |(lan, _)| lan.reach(now));
        json!({"link": inner.link, "peers": peers, "near": near, "samples": inner.room.stats,
            "worked": done, "posted": inner.posted.len()})
    }

    fn send(&self, inner: &Inner, kind: &str, bytes: Vec<u8>) {
        let topic = wire::topic(&inner.room.world, kind);
        let _ = self.network.send(Packet { topic, bytes });
    }

    pub fn from_game(&self, message: &Value) {
        let now = now_ms();
        match message["t"].as_str() {
            Some("pos") => {
                if let Ok(sample) = serde_json::from_value::<Sample>(message["at"].clone()) {
                    let mut inner = lock(&self.inner);
                    inner.stamp = now.max(inner.stamp + 1);
                    let time = inner.stamp;
                    if let Some(feed) = message["feed"].as_u64() {
                        inner.room.feed_ms = feed.clamp(FEED_MIN_MS, STEP_MS);
                    }
                    for one in message["extra"].as_array().into_iter().flatten() {
                        inner.mark += 1;
                        let mark = inner.mark;
                        inner.extra.push((mark, one.clone()));
                        inner.fresh.push_back((mark, one.clone(), NEAR_REPEAT));
                    }
                    inner.near(sample, time, now);
                    if inner.floating {
                        inner.pending.pop();
                        inner.stamps.pop();
                    }
                    inner.pending.push(sample);
                    inner.stamps.push(time);
                    inner.floating = time + STEP_SLACK_MS < inner.anchor + STEP_MS;
                    if !inner.floating {
                        inner.anchor = time;
                    }
                    let path = std::mem::take(&mut inner.pending);
                    let times = std::mem::take(&mut inner.stamps);
                    let (extra, used) = pack(&inner.extra);
                    let en = inner.extra.first().map_or(0, |(mark, _)| *mark);
                    match inner
                        .room
                        .movement_with(path, times.clone(), extra, en, now)
                    {
                        Ok(Some(bytes)) => {
                            inner.extra.drain(..used);
                            inner.anchor = time;
                            inner.floating = false;
                            self.send(&inner, "move", bytes);
                        }
                        Ok(None) => inner.floating = false,
                        Err(path) => {
                            inner.stamps = times[times.len() - path.len()..].to_vec();
                            inner.pending = path;
                        }
                    }
                    inner.sweep(now);
                    drop(inner);
                    self.resend(now);
                }
            }
            Some("chat") => {
                let mut inner = lock(&self.inner);
                let text = message["text"].as_str().unwrap_or_default();
                let name = inner.room.name.clone();
                let name = message["as"].as_str().unwrap_or(&name);
                match inner.room.say_as(name, text, now) {
                    Some(bytes) => self.send(&inner, "chat", bytes),
                    None => inner.tell(
                        json!({"t": "notice", "text": "That was too fast. Try again in a moment."}),
                    ),
                }
            }
            Some("name") => {
                lock(&self.inner)
                    .room
                    .rename(message["name"].as_str().unwrap_or_default());
                self.save();
            }
            Some("inspect") => {
                let item = message["item"].as_str().unwrap_or_default();
                if item.len() == 64 && item.bytes().all(|b| b.is_ascii_hexdigit()) {
                    let mut work = lock(&self.work);
                    if !work.done.contains_key(item) {
                        work.queue.retain(|q| q != item);
                        work.queue.push_front(item.to_owned());
                        self.wake.notify_all();
                    }
                }
            }
            Some("wallet") => {
                let inner = lock(&self.inner);
                match &inner.payer {
                    Some(payer) => drop(payer.send(Order::Quote)),
                    None => inner.tell(json!({"t": "wallet", "error": "no blockchain module"})),
                }
            }
            Some("claim") => {
                let items = message["items"].as_array().into_iter().flatten();
                self.post(items.filter_map(Value::as_str));
                self.save();
            }
            _ => {}
        }
    }

    pub fn from_network(&self, topic: &str, bytes: &[u8], live: bool) {
        let now = now_ms();
        let mut inner = lock(&self.inner);
        if topic == wire::topic(&inner.room.world, "board") {
            let done = lock(&self.work).done.clone();
            let before = inner.judged.clone();
            inner.judge(bytes, &done);
            let changed = before != inner.judged;
            drop(inner);
            if changed {
                self.save();
            }
            return;
        }
        if topic != wire::topic(&inner.room.world, "chat")
            && topic != wire::topic(&inner.room.world, "move")
        {
            return;
        }
        let heard = inner.room.receive(bytes, live, now);
        inner.hear(heard, live);
    }

    fn post<'a>(&self, items: impl Iterator<Item = &'a str>) {
        let done = lock(&self.work).done.clone();
        let mut inner = lock(&self.inner);
        for item in items {
            let Some(result) = done.get(item) else {
                continue;
            };
            if let Entry::Vacant(entry) = inner.posted.entry(item.to_owned()) {
                entry.insert(Posted::new(result, now_ms() + RESEND_MS));
                let claim = inner.hunt.claim(&inner.room.key, result);
                match &inner.payer {
                    Some(payer) => drop(payer.send(Order::Claim(item.to_owned(), claim))),
                    None => self.send(&inner, "claims", claim),
                }
                inner.tell(json!({"t": "sent", "item": item}));
            }
        }
    }

    pub fn pay_with(self: &Arc<Self>, call: Call) -> std::io::Result<()> {
        let hunt: String = lock(&self.inner).hunt.treasure.chars().take(16).collect();
        let mut payer = Payer::open(self.store.with_extension(format!("{hunt}.paid.json")), call)?;
        let (orders, queue) = std::sync::mpsc::channel();
        {
            let mut inner = lock(&self.inner);
            let Inner {
                posted,
                judged,
                unsent,
                ..
            } = &mut *inner;
            posted.retain(|item, _| {
                let kept = judged.contains_key(item) || payer.knows(item) || payer.waits(item);
                if !kept {
                    unsent.insert(item.clone());
                }
                kept
            });
            inner.payer = Some(orders);
            inner.settled = payer.settled().into_iter().collect();
        }
        self.save();
        let session = Arc::downgrade(self);
        std::thread::Builder::new()
            .name("claim-pay".into())
            .spawn(move || loop {
                let order = queue.recv_timeout(PAY_EVERY);
                let Some(session) = session.upgrade() else {
                    return;
                };
                if lock(&session.work).closed {
                    return;
                }
                match order {
                    Ok(Order::Quote) => {
                        let mut answer = payer
                            .quote()
                            .unwrap_or_else(|error| json!({ "error": error }));
                        answer["t"] = json!("wallet");
                        lock(&session.inner).tell(answer);
                        continue;
                    }
                    Ok(Order::Claim(item, claim)) => payer.order(item, claim),
                    Err(std::sync::mpsc::RecvTimeoutError::Timeout) => {}
                    Err(std::sync::mpsc::RecvTimeoutError::Disconnected) => return,
                }
                for event in payer.step() {
                    session.paid(event);
                }
            })?;
        Ok(())
    }

    fn paid(&self, event: Event) {
        let mut inner = lock(&self.inner);
        match event {
            Event::Paid { item, fee } => {
                inner.tell(json!({"t": "paid", "item": item, "fee": fee}));
            }
            Event::Final { item } => {
                inner.tell(json!({"t": "final", "item": item}));
                let next = now_ms() + ANSWER_MS;
                if let Some(posted) = inner.posted.get_mut(&item) {
                    posted.next = next;
                    posted.pause = ANSWER_MS;
                }
                inner.resend_at = inner.resend_at.min(next);
                inner.settled.insert(item);
            }
            Event::Waiting { item, why } => {
                inner.tell(json!({"t": "waiting", "item": item, "why": why}));
            }
            Event::Unsent { item, why } => {
                inner.posted.remove(&item);
                inner.tell(json!({"t": "unsent", "item": item, "why": why}));
                drop(inner);
                self.save();
            }
        }
    }

    pub fn sent_as(&self, packet: Packet, hash: &str) {
        let mut inner = lock(&self.inner);
        if inner.hunt.judge(&packet.bytes).is_some() {
            inner.hashes.push_back((hash.to_owned(), packet));
            if inner.hashes.len() > HASHES_KEEP {
                inner.hashes.pop_front();
            }
        }
    }

    pub fn lost(&self, hash: &str) {
        let packet = {
            let mut inner = lock(&self.inner);
            let at = inner.hashes.iter().position(|(sent, _)| sent == hash);
            at.and_then(|at| inner.hashes.remove(at))
        };
        if let Some((_, packet)) = packet {
            self.refused(&packet);
        }
    }

    pub fn refused(&self, packet: &Packet) {
        let mut inner = lock(&self.inner);
        if let Some(claim) = inner.hunt.judge(&packet.bytes) {
            let next = now_ms() + REFUSED_MS;
            for posted in inner.posted.values_mut() {
                if posted.key == claim.key {
                    posted.next = next;
                    posted.pause = RESEND_MS / 2;
                }
            }
            inner.resend_at = inner.resend_at.min(next);
        }
    }

    fn resend(&self, now: u64) {
        let due = lock(&self.inner).unanswered(now);
        for item in due {
            let Some(result) = lock(&self.work).done.get(&item).copied() else {
                continue;
            };
            let inner = lock(&self.inner);
            let claim = inner.hunt.claim(&inner.room.key, &result);
            self.send(&inner, "claims", claim);
        }
    }

    fn save(&self) {
        let _saving = lock(&self.saving);
        let done: BTreeMap<String, String> = lock(&self.work)
            .done
            .iter()
            .map(|(item, result)| (item.clone(), hex::encode(result)))
            .collect();
        let state = {
            let inner = lock(&self.inner);
            let sent: BTreeSet<&String> = inner.posted.keys().chain(&inner.unsent).collect();
            json!({"treasure": inner.hunt.treasure, "name": inner.room.name, "done": done,
                "sent": sent, "judged": inner.judged})
        };
        if let Err(error) = write_private(&self.store, state.to_string().as_bytes()) {
            eprintln!("cannot save progress: {error}");
        }
    }

    fn run_work(&self) {
        let (world, seed, pow) = {
            let inner = lock(&self.inner);
            (
                inner.hunt.world.clone(),
                inner.hunt.seed.clone(),
                inner.hunt.pow.clone(),
            )
        };
        loop {
            let item = {
                let mut work = lock(&self.work);
                loop {
                    if work.closed {
                        return;
                    }
                    if let Some(item) = work.queue.front() {
                        break item.clone();
                    }
                    work = self.wake.wait(work).unwrap_or_else(|e| e.into_inner());
                }
            };
            let mut told = 0;
            let result = hunt::work(hunt::item_hash(&world, &seed, &item), &pow, |step| {
                let share = u64::from(step) * 100 / u64::from(pow.steps.max(1));
                if share > told {
                    told = share;
                    lock(&self.inner).tell(json!({"t": "work", "item": item, "share": share}));
                }
                !lock(&self.work).closed
            });
            let Some(result) = result else {
                return;
            };
            {
                let mut work = lock(&self.work);
                work.queue.retain(|q| *q != item);
                work.done.insert(item.clone(), result);
            }
            self.save();
            {
                let inner = lock(&self.inner);
                inner.tell(json!({"t": "done", "item": item, "state": inner.state(&item)}));
            }
        }
    }
}

impl Inner {
    fn hear(&mut self, heard: Heard, live: bool) {
        match heard {
            Heard::Nothing => {}
            Heard::Chat(line) => {
                self.tell(json!({"t": "chat", "id": line.from, "who": line.name, "text": line.text, "old": !live}));
            }
            Heard::Move {
                id,
                name,
                path,
                times,
                seq,
                extra,
            } => {
                self.known.insert(id.clone());
                self.tell(
                    json!({"t": "peer", "id": id, "name": name, "path": path, "times": times,
                    "seq": seq, "extra": extra}),
                );
            }
            Heard::Left(id) => {
                self.known.remove(&id);
                self.tell(json!({"t": "left", "id": id}));
            }
        }
    }

    fn near(&mut self, sample: Sample, time: u64, now: u64) {
        let Inner {
            lan,
            fresh,
            room,
            shown,
            ..
        } = self;
        let Some((lan, socket)) = lan.as_ref().filter(|(lan, _)| lan.reach(now) > 0) else {
            fresh.clear();
            return;
        };
        let still =
            |(last, at): &(Sample, u64)| *last == sample && now.saturating_sub(*at) < STILL_MS;
        if fresh.is_empty() && shown.as_ref().is_some_and(still) {
            return;
        }
        fresh.retain(|(_, one, _)| one.to_string().len() <= NEAR_EXTRA);
        let (mut extra, mut size) = (Vec::new(), 0);
        for (mark, one, left) in fresh.iter_mut() {
            size += one.to_string().len() + 24;
            if size > NEAR_EXTRA + 24 {
                break;
            }
            extra.push((*mark, one.clone()));
            *left -= 1;
        }
        fresh.retain(|(_, _, left)| *left > 0);
        let seq = room.next_seq(now);
        for (to, bytes) in lan.pos(seq, time, sample, &room.name, extra, now) {
            let _ = socket.send_to(&bytes, to);
        }
        *shown = Some((sample, now));
    }

    fn tell(&self, message: Value) {
        if let Some(game) = &self.game {
            let _ = game.send(message);
        }
    }

    fn state(&self, item: &str) -> &'static str {
        match self.judged.get(item) {
            Some(true) => "treasure",
            Some(false) => "empty",
            None if self.posted.contains_key(item) => "sent",
            None => "worked",
        }
    }

    fn unanswered(&mut self, now: u64) -> Vec<String> {
        if now < self.resend_at {
            return Vec::new();
        }
        self.resend_at = now + RESEND_CHECK_MS;
        let mut due = Vec::new();
        for (item, posted) in &mut self.posted {
            if self.judged.contains_key(item)
                || self.payer.is_some() && !self.settled.contains(item)
            {
                continue;
            }
            if now >= posted.next {
                posted.pause = (posted.pause * 2).min(RESEND_MAX_MS);
                posted.next = now + posted.pause;
                due.push(item.clone());
            }
            self.resend_at = self.resend_at.min(posted.next);
        }
        due
    }

    fn sweep(&mut self, now: u64) {
        let here: BTreeSet<String> = self.room.peers(now).keys().cloned().collect();
        let gone: Vec<String> = self.known.difference(&here).cloned().collect();
        for id in gone {
            self.known.remove(&id);
            self.tell(json!({"t": "left", "id": id}));
        }
    }

    fn room_for_finder(&mut self, id: &str, place: u32) -> bool {
        if self.verdicts.contains_key(id) || self.verdicts.len() < 2 * NOTICES {
            return true;
        }
        let last = self
            .verdicts
            .iter()
            .filter(|(_, verdict)| verdict["mine"] == false)
            .max_by_key(|(_, verdict)| verdict["place"].as_u64())
            .filter(|(_, verdict)| verdict["place"].as_u64() > Some(u64::from(place)))
            .map(|(id, _)| id.clone());
        last.is_some_and(|last| self.verdicts.remove(&last).is_some())
    }

    fn judge(&mut self, bytes: &[u8], done: &BTreeMap<String, [u8; 32]>) {
        let Some((signer, body)) = wire::open(bytes) else {
            return;
        };
        let Body::Verdict {
            world,
            hunt,
            player,
            key,
            found,
            place,
            salt,
        } = body
        else {
            return;
        };
        let mine = player == self.room.me();
        let answer = Answer {
            salt,
            key: key.clone(),
        };
        if signer != self.organiser
            || world != self.hunt.world
            || hunt != self.hunt.treasure
            || found && !answer.fits(&self.hunt)
            || !(mine || found && self.room_for_finder(&format!("{player}{key}"), place))
        {
            return;
        }
        let who = if mine {
            self.room.name.clone()
        } else {
            self.room
                .peers(now_ms())
                .get(&player)
                .map_or_else(|| player.chars().take(8).collect(), |p| p.name.clone())
        };
        let item = done
            .iter()
            .find(|(_, result)| mine && wire::public_hex(&hunt::item_key(result)) == key)
            .map(|(item, _)| item.clone());
        if let Some(item) = &item {
            self.judged.insert(item.clone(), found);
        }
        let verdict = json!({"t": "verdict", "who": who, "mine": mine, "found": found, "place": place, "item": item});
        if self
            .verdicts
            .insert(format!("{player}{key}"), verdict.clone())
            .is_none()
        {
            self.tell(verdict);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::wire::PowParams;
    use std::sync::mpsc::{channel, Receiver};
    use std::time::Duration;

    const FAST: PowParams = PowParams {
        mem_kib: 64,
        steps: 4,
    };

    struct Player {
        session: Arc<Session>,
        game: Receiver<Value>,
        network: Receiver<Packet>,
    }

    fn item(n: u8) -> String {
        hex::encode([n; 32])
    }

    fn answer() -> Answer {
        let result = hunt::work(hunt::item_hash("w", "s", &item(7)), &FAST, |_| true).unwrap();
        Answer {
            salt: "5a".repeat(32),
            key: wire::public_hex(&hunt::item_key(&result)),
        }
    }

    fn hunt() -> Hunt {
        Hunt {
            world: "w".into(),
            seed: "s".into(),
            pow: FAST,
            treasure: answer().commitment(),
            hints: vec!["under glass".into()],
        }
    }

    fn organiser() -> SigningKey {
        SigningKey::from_bytes(&[9; 32])
    }

    fn folder(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("glassworks-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        dir
    }

    fn join(name: &str, dir: &Path) -> Player {
        let (network, sent) = channel();
        let session =
            Session::start(hunt(), wire::public_hex(&organiser()), name, dir, network).unwrap();
        let (game, heard) = channel();
        session.attach(game);
        Player {
            session,
            game: heard,
            network: sent,
        }
    }

    fn wait(from: &Receiver<Value>, kind: &str) -> Value {
        loop {
            let message = from.recv_timeout(Duration::from_secs(20)).expect(kind);
            if message["t"] == kind {
                return message;
            }
        }
    }

    fn deliver(from: &Player, to: &Player) {
        while let Ok(packet) = from.network.try_recv() {
            to.session.from_network(&packet.topic, &packet.bytes, true);
        }
    }

    #[test]
    fn two_players_meet_talk_and_part() {
        let (a, b) = (join("Ada", &folder("a")), join("Bruno", &folder("b")));
        let welcome = wait(&b.game, "welcome");
        assert_eq!(welcome["hints"][0], "under glass");
        a.session
            .from_game(&json!({"t": "pos", "at": [1.0, 0.0, 2.0, 0.5, 0, 1.0]}));
        a.session.from_game(&json!({"t": "chat", "text": "hello"}));
        deliver(&a, &b);
        let peer = wait(&b.game, "peer");
        assert_eq!(
            (&peer["name"], &peer["path"][0][2]),
            (&json!("Ada"), &json!(2.0))
        );
        assert_eq!(wait(&b.game, "chat")["text"], "hello");
        a.session.detach();
        deliver(&a, &b);
        assert_eq!(wait(&b.game, "left")["id"], peer["id"]);
    }

    fn free_ports() -> u16 {
        loop {
            let first = UdpSocket::bind("127.0.0.1:0").unwrap();
            let port = first.local_addr().unwrap().port();
            if port < u16::MAX && UdpSocket::bind(("127.0.0.1", port + 1)).is_ok() {
                return port;
            }
        }
    }

    fn neighbours(a: &Player, b: &Player) {
        let config = lan::Config {
            bind: ([127, 0, 0, 1], free_ports()).into(),
            span: 2,
            hello: vec![[127, 0, 0, 1].into()],
            loopback: true,
        };
        a.session.nearby(config.clone()).unwrap();
        b.session.nearby(config).unwrap();
        let end = std::time::Instant::now() + Duration::from_secs(10);
        while a.session.summary()["near"] != 1 || b.session.summary()["near"] != 1 {
            assert!(
                std::time::Instant::now() < end,
                "the players did not find each other"
            );
            std::thread::sleep(Duration::from_millis(20));
        }
    }

    fn walk(player: &Player, from: usize, steps: usize, extra: &dyn Fn(usize) -> Vec<Value>) {
        for n in from..from + steps {
            let at = json!([n as f32 * 0.1, 0.0, 2.0, 0.5, 0, 2.0]);
            player
                .session
                .from_game(&json!({"t": "pos", "at": at, "extra": extra(n)}));
            std::thread::sleep(Duration::from_millis(50));
        }
    }

    fn peers(player: &Player) -> Vec<Value> {
        std::thread::sleep(Duration::from_millis(200));
        std::iter::from_fn(|| player.game.try_recv().ok())
            .filter(|message| message["t"] == "peer")
            .collect()
    }

    fn all<'a>(messages: &'a [Value], field: &'a str) -> Vec<&'a Value> {
        let lists = messages
            .iter()
            .filter_map(|message| message[field].as_array());
        lists.flatten().collect()
    }

    #[test]
    fn positions_reach_a_neighbour_without_messaging_and_messaging_adds_nothing_twice() {
        let (a, b) = (
            join("Ada", &folder("near-a")),
            join("Bruno", &folder("near-b")),
        );
        neighbours(&a, &b);
        let stones = |n: usize| {
            if n % 10 == 3 {
                vec![json!({"k": "stone", "n": n})]
            } else {
                vec![]
            }
        };
        b.session
            .from_game(&json!({"t": "pos", "at": [0.0, 0.0, 0.0, 0.0, 0, 0.0], "feed": 50}));
        walk(&a, 0, 40, &stones);
        let fast = peers(&b);
        let times: Vec<u64> = all(&fast, "times")
            .iter()
            .filter_map(|t| t.as_u64())
            .collect();
        assert!(times.len() >= 36, "{} of 40 samples arrived", times.len());
        assert!(times.windows(2).all(|pair| pair[0] < pair[1]));
        assert!(fast
            .windows(2)
            .all(|pair| pair[0]["seq"].as_u64() < pair[1]["seq"].as_u64()));
        assert_eq!(all(&fast, "extra").len(), 4);
        assert_eq!(fast[0]["name"], "Ada");
        deliver(&a, &b);
        walk(&a, 40, 4, &|_| vec![]);
        let after = peers(&b);
        assert!(all(&after, "times").len() <= 4);
        assert_eq!(all(&after, "extra").len(), 0);
        let stats = b.session.summary()["samples"].clone();
        assert!(stats["repeated"].as_u64() >= Some(6), "{stats}");
        assert_eq!(
            stats["extras_repeated"].as_u64().map(|n| n >= 4),
            Some(true),
            "{stats}"
        );
        assert_eq!(stats["relayed"], 0);
        a.session.detach();
        assert_eq!(wait(&b.game, "left")["id"], fast[0]["id"]);
    }

    #[test]
    fn a_game_that_asks_for_nothing_gets_five_samples_a_second_and_remote_players_the_same() {
        let (a, b) = (
            join("Ada", &folder("slow-a")),
            join("Bruno", &folder("slow-b")),
        );
        let c = join("Cleo", &folder("slow-c"));
        neighbours(&a, &b);
        b.session
            .from_game(&json!({"t": "pos", "at": [0.0, 0.0, 0.0, 0.0, 0, 0.0]}));
        walk(&a, 0, 60, &|n| {
            if n == 30 {
                vec![json!({"k": "stone"})]
            } else {
                vec![]
            }
        });
        let near = peers(&b);
        let shown = all(&near, "times").len();
        assert!((13..=16).contains(&shown), "{shown} samples in 3 s");
        assert_eq!(all(&near, "extra").len(), 1);
        while let Ok(packet) = a.network.try_recv() {
            c.session.from_network(&packet.topic, &packet.bytes, true);
            b.session.from_network(&packet.topic, &packet.bytes, true);
        }
        let far = peers(&c);
        let times: Vec<u64> = all(&far, "times")
            .iter()
            .filter_map(|t| t.as_u64())
            .collect();
        assert!(
            (12..=16).contains(&times.len()),
            "{} samples for the remote player",
            times.len()
        );
        assert!(
            times.windows(2).all(|pair| pair[1] - pair[0] >= 150),
            "{times:?}"
        );
        assert_eq!(all(&far, "extra").len(), 1);
        assert_eq!(all(&peers(&b), "extra").len(), 0);
        assert!(far
            .iter()
            .all(|message| message["path"].as_array().map(Vec::len) <= Some(16)));
    }

    fn verdict(player: &Player, claim: &hunt::Claim, salt: String) -> Value {
        let body = Body::Verdict {
            world: "w".into(),
            hunt: hunt().treasure,
            player: claim.player.clone(),
            key: claim.key.clone(),
            found: answer().wins(claim),
            place: 1,
            salt,
        };
        let bytes = wire::seal(&organiser(), &body);
        player
            .session
            .from_network(&wire::topic("w", "board"), &bytes, true);
        wait(&player.game, "verdict")
    }

    #[test]
    fn the_player_chooses_each_claim_and_learns_the_answer_only_from_the_verdict() {
        let dir = folder("post");
        let a = join("Ada", &dir);
        for n in [5, 6, 7] {
            a.session
                .from_game(&json!({"t": "inspect", "item": item(n)}));
            assert_eq!(wait(&a.game, "done")["state"], "worked");
        }
        assert!(a.network.try_recv().is_err());
        a.session
            .from_game(&json!({"t": "claim", "items": [item(6), item(7), item(9)]}));
        let claims: Vec<_> = (0..2)
            .map(|_| {
                let packet = a.network.recv_timeout(Duration::from_secs(5)).unwrap();
                hunt().judge(&packet.bytes).unwrap()
            })
            .collect();
        assert!(a.network.try_recv().is_err());
        a.session
            .from_game(&json!({"t": "claim", "items": [item(6)]}));
        assert!(a.network.try_recv().is_err());
        let rival = hunt::Claim {
            player: "ab".into(),
            key: answer().key,
        };
        assert_eq!(verdict(&a, &rival, answer().salt)["item"], Value::Null);
        assert_eq!(verdict(&a, &claims[0], String::new())["found"], false);
        let won = verdict(&a, &claims[1], answer().salt);
        assert_eq!(
            (&won["found"], &won["item"]),
            (&json!(true), &json!(item(7)))
        );
        a.session.close();
        let again = join("Ada", &dir);
        let done = wait(&again.game, "welcome")["done"].clone();
        let states: Vec<_> = (0..3).map(|i| done[i]["state"].as_str().unwrap()).collect();
        assert_eq!(states, ["worked", "empty", "treasure"]);
    }

    #[test]
    fn finished_work_survives_a_restart_and_stays_private() {
        use std::os::unix::fs::PermissionsExt;
        let dir = folder("save");
        let a = join("Ada", &dir);
        a.session
            .from_game(&json!({"t": "inspect", "item": item(7)}));
        wait(&a.game, "done");
        a.session.close();
        let again = join("Ada", &dir);
        assert_eq!(wait(&again.game, "welcome")["done"][0]["state"], "worked");
        for file in ["player.key", "w.json"] {
            let mode = std::fs::metadata(dir.join(file))
                .unwrap()
                .permissions()
                .mode();
            assert_eq!(mode & 0o777, 0o600);
        }
    }

    #[test]
    fn wrong_claims_of_others_cannot_crowd_out_verdicts() {
        let a = join("Ada", &folder("crowd"));
        let me = wait(&a.game, "welcome")["me"].as_str().unwrap().to_owned();
        let verdict = |player: &str, key: String, found, place| {
            let body = Body::Verdict {
                world: "w".into(),
                hunt: hunt().treasure,
                player: player.to_owned(),
                key,
                found,
                place,
                salt: if found { answer().salt } else { String::new() },
            };
            let bytes = wire::seal(&organiser(), &body);
            a.session
                .from_network(&wire::topic("w", "board"), &bytes, true);
        };
        for n in 0..300 {
            verdict("ab", n.to_string(), false, n);
        }
        verdict(&me, "cd".into(), false, 301);
        verdict("ab", answer().key, true, 1);
        assert_eq!(wait(&a.game, "verdict")["place"], 301);
        assert_eq!(wait(&a.game, "verdict")["found"], true);
        assert!(a.game.try_recv().is_err());
    }

    #[test]
    fn a_claim_is_sent_again_until_its_verdict_arrives() {
        let a = join("Ada", &folder("resend"));
        a.session
            .from_game(&json!({"t": "inspect", "item": item(7)}));
        wait(&a.game, "done");
        a.session
            .from_game(&json!({"t": "claim", "items": [item(7)]}));
        let claims = || {
            std::iter::from_fn(|| a.network.try_recv().ok())
                .filter(|packet| packet.topic == wire::topic("w", "claims"))
                .filter_map(|packet| hunt().judge(&packet.bytes))
                .collect::<Vec<_>>()
        };
        let start = now_ms();
        let claim = claims().remove(0);
        a.session.resend(start);
        assert_eq!(claims(), []);
        a.session.resend(start + 2 * RESEND_MS);
        assert_eq!(claims(), std::slice::from_ref(&claim));
        a.session.resend(start + 3 * RESEND_MS);
        assert_eq!(claims(), []);
        let body = Body::Verdict {
            world: "w".into(),
            hunt: hunt().treasure,
            player: claim.player,
            key: claim.key,
            found: false,
            place: 1,
            salt: String::new(),
        };
        a.session.from_network(
            &wire::topic("w", "board"),
            &wire::seal(&organiser(), &body),
            true,
        );
        a.session.resend(start + 100 * RESEND_MS);
        assert_eq!(claims(), []);
    }

    #[test]
    fn a_claim_the_network_refused_is_sent_again_soon() {
        let a = join("Ada", &folder("refused"));
        a.session
            .from_game(&json!({"t": "inspect", "item": item(7)}));
        wait(&a.game, "done");
        a.session
            .from_game(&json!({"t": "claim", "items": [item(7)]}));
        let first = a.network.try_recv().unwrap();
        let now = now_ms();
        a.session.resend(now);
        a.session.refused(&first);
        a.session.resend(now);
        assert!(a.network.try_recv().is_err());
        a.session.resend(now + 2 * REFUSED_MS);
        assert_eq!(a.network.try_recv().unwrap().bytes, first.bytes);
        a.session.resend(now + RESEND_MS / 2);
        assert!(a.network.try_recv().is_err());
    }

    #[test]
    fn a_lost_claim_is_sent_again_without_the_game() {
        let a = join("Ada", &folder("lost"));
        a.session
            .from_game(&json!({"t": "inspect", "item": item(7)}));
        wait(&a.game, "done");
        a.session
            .from_game(&json!({"t": "claim", "items": [item(7)]}));
        let packet = a.network.recv_timeout(Duration::from_secs(5)).unwrap();
        a.session.detach();
        a.session.sent_as(packet, "0x1");
        a.session.lost("0x1");
        let again = loop {
            let packet = a.network.recv_timeout(Duration::from_secs(15)).unwrap();
            if let Some(claim) = hunt().judge(&packet.bytes) {
                break claim;
            }
        };
        assert!(answer().wins(&again));
    }

    #[test]
    fn an_early_finder_is_kept_when_verdicts_are_full() {
        let a = join("Ada", &folder("full"));
        let topic = wire::topic("w", "board");
        let verdict = |n: u32| {
            let body = Body::Verdict {
                world: "w".into(),
                hunt: hunt().treasure,
                player: format!("player{n}"),
                key: answer().key,
                found: true,
                place: n,
                salt: answer().salt,
            };
            wire::seal(&organiser(), &body)
        };
        for n in 2..2 + 2 * NOTICES as u32 {
            a.session.from_network(&topic, &verdict(n), true);
        }
        a.session.from_network(&topic, &verdict(5000), true);
        a.session.from_network(&topic, &verdict(1), true);
        let (game, heard) = channel();
        a.session.attach(game);
        assert_eq!(wait(&heard, "verdict")["place"], 1);
        assert_eq!(lock(&a.session.inner).verdicts.len(), 2 * NOTICES);
    }

    #[test]
    fn only_the_organiser_with_the_right_answer_can_name_a_winner() {
        let a = join("Ada", &folder("verdict"));
        let body = |salt: String| Body::Verdict {
            world: "w".into(),
            hunt: hunt().treasure,
            player: "ab".into(),
            key: answer().key,
            found: true,
            place: 1,
            salt,
        };
        let topic = wire::topic("w", "board");
        let liar = SigningKey::from_bytes(&[3; 32]);
        for bytes in [
            wire::seal(&liar, &body(answer().salt)),
            wire::seal(&organiser(), &body("00".repeat(32))),
            wire::seal(&organiser(), &body(answer().salt)),
        ] {
            a.session.from_network(&topic, &bytes, true);
        }
        assert_eq!(wait(&a.game, "verdict")["found"], true);
        assert!(a.game.try_recv().is_err());
    }

    #[test]
    fn a_restart_sends_unjudged_claims_again_and_not_judged_ones() {
        let dir = folder("restart-post");
        let a = join("Ada", &dir);
        for n in [6, 7] {
            a.session
                .from_game(&json!({"t": "inspect", "item": item(n)}));
            wait(&a.game, "done");
        }
        a.session
            .from_game(&json!({"t": "claim", "items": [item(6), item(7)]}));
        let claims: Vec<_> = (0..2)
            .map(|_| {
                let packet = a.network.recv_timeout(Duration::from_secs(5)).unwrap();
                hunt().judge(&packet.bytes).unwrap()
            })
            .collect();
        verdict(&a, &claims[0], String::new());
        a.session.close();
        let again = join("Ada", &dir);
        let packet = again.network.recv_timeout(Duration::from_secs(5)).unwrap();
        assert_eq!(hunt().judge(&packet.bytes).unwrap(), claims[1]);
        assert!(again.network.try_recv().is_err());
    }

    #[test]
    fn with_a_wallet_claims_are_never_sent_as_messages_and_a_failed_one_can_be_sent_again() {
        let dir = folder("wallet");
        let first = join("Ada", &dir);
        first
            .session
            .from_game(&json!({"t": "inspect", "item": item(7)}));
        wait(&first.game, "done");
        let claim = json!({"t": "claim", "items": [item(7)]});
        first.session.from_game(&claim);
        first.session.close();
        drop(first);
        let again = join("Ada", &dir);
        again
            .session
            .pay_with(Box::new(|_, _| Err("The node is not running.".into())))
            .unwrap();
        assert_eq!(lock(&again.session.inner).state(&item(7)), "worked");
        again.session.from_game(&json!({"t": "wallet"}));
        assert_eq!(
            wait(&again.game, "wallet")["error"],
            "The node is not running."
        );
        again.session.from_game(&claim);
        assert_eq!(
            wait(&again.game, "unsent")["why"],
            "The node is not running."
        );
        assert_eq!(lock(&again.session.inner).state(&item(7)), "worked");
        again.session.resend(now_ms() + 100 * RESEND_MS);
        assert!(again.network.try_recv().is_err());
    }

    #[test]
    fn a_paid_claim_asks_for_its_answer_only_after_it_is_final() {
        let a = join("Ada", &folder("asks"));
        a.session
            .from_game(&json!({"t": "inspect", "item": item(7)}));
        wait(&a.game, "done");
        a.session
            .pay_with(Box::new(|_, _| Err("The node is not running.".into())))
            .unwrap();
        let result = lock(&a.session.work).done[&item(7)];
        lock(&a.session.inner)
            .posted
            .insert(item(7), Posted::new(&result, 0));
        let start = now_ms();
        a.session.resend(start + 100 * RESEND_MS);
        assert!(a.network.try_recv().is_err());
        lock(&a.session.inner).resend_at = 0;
        a.session.paid(Event::Final { item: item(7) });
        a.session.resend(now_ms() + 2 * ANSWER_MS);
        let packet = a.network.try_recv().unwrap();
        assert!(answer().wins(&hunt().judge(&packet.bytes).unwrap()));
        assert!(a.network.try_recv().is_err());
    }
}
