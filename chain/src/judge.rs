use crate::mail::{Delivery, Mail};
use crate::{Failure, Range, bytes32, finalized, funding, node, read_answer, within};
use glassworks_net::relay::{Heard, Limits, Post, Relay};
use glassworks_net::session::{now_ms, open_hunt};
use glassworks_net::wire;
use lb_zone_sdk::adapter::NodeHttpClient;
use lb_zone_sdk::key_management_system_service::keys::{Ed25519Key, ZkPublicKey};
use lb_zone_sdk::node_types::{ChannelId, Inscription};
use lb_zone_sdk::sequencer::{Error, Event, SequencerChannelView, SequencerConfig, ZoneSequencer};
use serde::Deserialize;
use serde_json::Value;
use std::collections::{BTreeMap, VecDeque};
use std::fs::File;
use std::io::Write;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::time::Duration;
use tokio::signal::unix::{SignalKind, signal};
use tokio::sync::mpsc::{Sender, channel};
use tokio::sync::watch::Receiver;
use tokio::task::JoinSet;

const PAUSE_MS: u64 = 5_000;
const SENT_KEEP: usize = 1024;
const INBOX: usize = 1024;
const SCAN_EVERY_S: u64 = 5;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Setup {
    node: String,
    from_slot: u64,
    hunt: PathBuf,
    answer: PathBuf,
    organiser_key: PathBuf,
    state: PathBuf,
    logosctl: Vec<String>,
    delivery: Value,
    #[serde(default)]
    limits: Limits,
    interim: Option<Interim>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Interim {
    channel: String,
    channel_key: PathBuf,
    funding: ZkPublicKey,
    #[serde(default = "default_fee")]
    max_tx_fee: u64,
    #[serde(default = "default_unmined")]
    unmined: usize,
}

const fn default_fee() -> u64 {
    1_000_000
}

const fn default_unmined() -> usize {
    1
}

struct Store {
    path: PathBuf,
    _lock: File,
}

struct Poster {
    sequencer: ZoneSequencer<NodeHttpClient>,
    view: Receiver<SequencerChannelView>,
    max_unmined: usize,
    signer: String,
    ready: bool,
    settled: bool,
    post_at: u64,
}

struct Service {
    relay: Relay,
    node: NodeHttpClient,
    next_slot: u64,
    reads: JoinSet<Result<Range, Failure>>,
    poster: Option<Poster>,
    store: Store,
    delivery: Delivery,
    board_topic: String,
    inbox: Sender<Mail>,
    scanned: bool,
    dirty: bool,
    sending: bool,
    send_at: u64,
    sent: VecDeque<(String, usize)>,
    dropped: BTreeMap<&'static str, u64>,
}

fn private(path: &Path) -> Result<(), Failure> {
    let explain = |e: &dyn std::fmt::Display| format!("{}: {e}", path.display());
    let mode = std::fs::metadata(path).map_err(|e| explain(&e))?;
    if mode.permissions().mode() & 0o077 != 0 {
        return Err(explain(&"other users can read this secret, use chmod 600").into());
    }
    Ok(())
}

fn secret(path: &Path) -> Result<[u8; 32], Failure> {
    let explain = |e: &dyn std::fmt::Display| format!("{}: {e}", path.display());
    private(path)?;
    let text = std::fs::read_to_string(path).map_err(|e| explain(&e))?;
    bytes32(text.trim()).map_err(|_| explain(&"expected 32 bytes of hex").into())
}

impl Store {
    fn open(dir: &Path, world: &str) -> Result<Self, Failure> {
        std::fs::create_dir_all(dir)?;
        let lock = File::create(dir.join(format!("{world}.lock")))?;
        lock.try_lock()
            .map_err(|_| "another relay is using this state folder")?;
        Ok(Self {
            path: dir.join(format!("{world}.json")),
            _lock: lock,
        })
    }

    fn load(&self) -> Result<Option<Value>, Failure> {
        match std::fs::read(&self.path) {
            Ok(bytes) => Ok(Some(serde_json::from_slice(&bytes)?)),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e.into()),
        }
    }

    fn save(&self, state: &Value) -> std::io::Result<()> {
        let fresh = self.path.with_extension("new");
        let mut file = File::options()
            .write(true)
            .create(true)
            .truncate(true)
            .mode(0o600)
            .open(&fresh)?;
        file.write_all(state.to_string().as_bytes())?;
        file.sync_all()?;
        std::fs::rename(fresh, &self.path)
    }
}

fn short(player: &str) -> &str {
    player.get(..8).unwrap_or(player)
}

impl Service {
    fn save(&mut self) {
        if self.dirty {
            match self.store.save(&self.relay.save()) {
                Ok(()) => self.dirty = false,
                Err(error) => eprintln!("cannot save the state: {error}"),
            }
        }
        for (why, count) in std::mem::take(&mut self.dropped) {
            println!("dropped {count}: {why}");
        }
    }

    fn scan(&mut self) {
        if self.reads.is_empty() {
            let (node, from) = (self.node.clone(), self.next_slot);
            self.reads
                .spawn(async move { finalized(&node, from).await });
        }
    }

    fn on_read(&mut self, read: Result<Range, Failure>) {
        let range = match read {
            Ok(range) => range,
            Err(error) => {
                eprintln!("cannot read the chain, will retry: {error}");
                if let Some(poster) = &mut self.poster {
                    poster.settled = false;
                }
                return;
            }
        };
        for data in &range.inscriptions {
            if let Some(entry) = self.relay.finalized(data) {
                self.dirty = true;
                println!(
                    "finalized player={} found={} place={}",
                    short(&entry.claim.player),
                    entry.found,
                    entry.place
                );
            }
        }
        self.next_slot = range.next;
        if !range.last {
            self.scan();
            return;
        }
        self.scanned = true;
        if let Some(poster) = &mut self.poster
            && poster.ready
            && let Some(view) = poster.sequencer.channel_history()
        {
            let payloads = view.iter().filter_map(|tx| tx.inscription());
            self.relay.view(payloads.map(|info| &info.payload[..]));
            poster.settled = true;
        }
    }

    fn on_event(&mut self, event: Event) {
        match event {
            Event::Ready => {
                println!("channel ready");
                if let Some(poster) = &mut self.poster {
                    poster.ready = true;
                    poster.settled = false;
                }
            }
            Event::BlocksProcessed { .. } => {
                if let Some(poster) = &mut self.poster {
                    poster.post_at = 0;
                }
                self.scan();
            }
            Event::TurnNotification { .. } => {}
        }
    }

    fn on_mail(&mut self, mail: Mail) {
        match mail {
            Mail::Link(state) => println!("delivery: {state}"),
            Mail::Message(bytes) if self.poster.is_none() => self.relay.repeat(&bytes),
            Mail::Message(bytes) => match self.relay.hear(&bytes) {
                Heard::Queued => self.dirty = true,
                Heard::Known => {}
                Heard::Invalid => *self.dropped.entry("not a valid claim").or_default() += 1,
                Heard::Refused(why) => *self.dropped.entry(why).or_default() += 1,
            },
            Mail::Sent(n, Ok(hash)) => {
                self.sending = false;
                self.dirty = true;
                self.relay.told(n, now_ms());
                let entry = &self.relay.board().entries()[n];
                println!(
                    "verdict player={} found={} place={}",
                    short(&entry.claim.player),
                    entry.found,
                    entry.place
                );
                self.sent.push_back((hash, n));
                if self.sent.len() > SENT_KEEP {
                    self.sent.pop_front();
                }
            }
            Mail::Sent(_, Err(error)) => {
                self.sending = false;
                self.send_at = now_ms() + PAUSE_MS;
                eprintln!("verdict not sent, will retry: {error}");
            }
            Mail::Lost(hash) => {
                if let Some(at) = self.sent.iter().position(|(sent, _)| *sent == hash)
                    && let Some((_, n)) = self.sent.remove(at)
                {
                    eprintln!("no peer took a verdict, will repeat it");
                    self.relay.retell(n);
                }
            }
        }
    }

    async fn post(&mut self) -> Result<(), Failure> {
        while self.reads.is_empty()
            && let Some(poster) = &mut self.poster
            && poster.settled
            && poster.sequencer.is_connected()
            && now_ms() >= poster.post_at
            && poster.unmined() < poster.max_unmined
            && let Some(post) = self.relay.next(now_ms())
        {
            if self.dirty {
                self.store.save(&self.relay.save())?;
                self.dirty = false;
            }
            let data = Inscription::new_unchecked(post.bytes().to_vec());
            let published = within(poster.sequencer.handle().publish(data))
                .await
                .unwrap_or_else(|why| Err(Error::Network(why)));
            match published {
                Ok((result, _)) => {
                    let id = hex::encode(result.tx.inscription().this_msg.as_ref());
                    match &post {
                        Post::Announcement(_) => println!("posted {} announcement", &id[..8]),
                        Post::Claim((player, _), _) => {
                            println!("posted {} player={}", &id[..8], short(player));
                        }
                    }
                    self.relay.sent(post);
                    self.dirty = true;
                }
                Err(error @ (Error::Network(_) | Error::Unavailable { .. })) => {
                    println!("post held back: {error}");
                    poster.post_at = now_ms() + PAUSE_MS;
                }
                Err(error) => return Err(error.into()),
            }
        }
        Ok(())
    }

    fn barred(&self) -> Option<&str> {
        self.poster.as_ref().and_then(|poster| {
            let view = poster.view.borrow();
            (view.channel.is_some() && view.own_key_index.is_none()).then_some(&poster.signer[..])
        })
    }

    fn tell(&mut self) {
        let now = now_ms();
        if self.sending || !self.scanned || now < self.send_at {
            return;
        }
        if let Some((n, bytes)) = self.relay.verdict(now) {
            self.sending = true;
            let (delivery, inbox) = (self.delivery.clone(), self.inbox.clone());
            let topic = self.board_topic.clone();
            tokio::spawn(async move {
                let result = delivery.send(&topic, &bytes).await;
                let _ = inbox.send(Mail::Sent(n, result)).await;
            });
        }
    }
}

impl Poster {
    fn new(setup: Interim, url: &str) -> Result<Self, Failure> {
        let key = Ed25519Key::from_bytes(&secret(&setup.channel_key)?);
        let signer = hex::encode(key.public_key().to_bytes());
        let channel = ChannelId::from(bytes32(&setup.channel)?);
        let mut config = SequencerConfig::new(funding(setup.funding, setup.max_tx_fee));
        config.backfill_batch_slots = 100_000;
        let sequencer = ZoneSequencer::init_with_config(channel, key, node(url)?, config, None);
        Ok(Self {
            view: sequencer.subscribe_channel_view(),
            sequencer,
            max_unmined: setup.unmined,
            signer,
            ready: false,
            settled: false,
            post_at: 0,
        })
    }

    fn unmined(&self) -> usize {
        let history = self.sequencer.channel_history().unwrap_or_default();
        let view = self.view.borrow();
        let tip = view.channel.as_ref().map(|channel| channel.tip_message);
        history
            .iter()
            .rev()
            .filter_map(|tx| tx.inscription())
            .take_while(|info| Some(info.this_msg) != tip)
            .count()
    }
}

async fn next_event(poster: &mut Option<Poster>) -> Event {
    match poster {
        Some(poster) => poster.sequencer.next_event().await,
        None => std::future::pending().await,
    }
}

pub async fn run(file: &str) -> Result<(), Failure> {
    let setup: Setup = serde_json::from_str(&std::fs::read_to_string(file)?)?;
    if setup.logosctl.is_empty() {
        return Err("logosctl must name the program to run".into());
    }
    let (hunt, organiser) = open_hunt(&std::fs::read_to_string(&setup.hunt)?)
        .ok_or("the hunt is not signed by its organiser")?;
    private(&setup.answer)?;
    let answer_file = setup.answer.to_str().ok_or("the answer path is not text")?;
    let answer = read_answer(answer_file, &hunt)?;
    let key = ed25519_dalek::SigningKey::from_bytes(&secret(&setup.organiser_key)?);
    if wire::public_hex(&key) != organiser {
        return Err("the organiser key did not sign this hunt".into());
    }
    let world = hunt.world.clone();
    let store = Store::open(&setup.state, &world)?;
    let mut relay = Relay::new(hunt, answer, key, setup.limits);
    if let Some(saved) = store.load()? {
        relay.restore(&saved)?;
        println!("restored {} waiting claims", relay.waiting());
    }
    let poster = setup
        .interim
        .map(|interim| Poster::new(interim, &setup.node))
        .transpose()?;
    println!(
        "claims are read from the chain{}",
        if poster.is_some() {
            "; INTERIM: claims from messaging are also posted, at the organiser's cost"
        } else {
            ""
        }
    );
    let delivery = Delivery {
        command: setup.logosctl,
        config: setup.delivery.to_string(),
    };
    let (inbox, mut mail) = channel(INBOX);
    let claims = wire::topic(&world, "claims");
    tokio::spawn(delivery.clone().listen(claims, inbox.clone()));
    let mut service = Service {
        relay,
        node: node(&setup.node)?,
        next_slot: setup.from_slot,
        reads: JoinSet::new(),
        poster,
        store,
        delivery,
        board_topic: wire::topic(&world, "board"),
        inbox,
        scanned: false,
        dirty: false,
        sending: false,
        send_at: 0,
        sent: VecDeque::new(),
        dropped: BTreeMap::new(),
    };
    let mut tick = tokio::time::interval(Duration::from_secs(1));
    let mut ticks = 0u64;
    let mut stop = signal(SignalKind::terminate())?;
    let mut interrupt = signal(SignalKind::interrupt())?;
    loop {
        tokio::select! {
            event = next_event(&mut service.poster), if service.reads.is_empty() => service.on_event(event),
            Some(read) = service.reads.join_next() => {
                service.on_read(read.unwrap_or_else(|error| Err(error.into())));
            }
            Some(mail) = mail.recv() => service.on_mail(mail),
            _ = tick.tick() => {
                if service.poster.is_none() && ticks % SCAN_EVERY_S == 0 {
                    service.scan();
                }
                ticks += 1;
                service.save();
            }
            _ = stop.recv() => break,
            _ = interrupt.recv() => break,
        }
        if let Some(signer) = service.barred() {
            return Err(format!("key {signer} may not post to this channel").into());
        }
        tokio::select! {
            posted = service.post() => posted?,
            _ = stop.recv() => break,
            _ = interrupt.recv() => break,
        }
        service.tell();
    }
    service.save();
    println!("stopped with {} waiting claims", service.relay.waiting());
    Ok(())
}
