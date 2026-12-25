use crate::mail::{Delivery, Mail};
use crate::{Failure, bytes32, funding, node};
use glassworks_net::relay::{Heard, Limits, Post, Relay};
use glassworks_net::session::{now_ms, open_hunt};
use glassworks_net::wire;
use lb_zone_sdk::adapter::NodeHttpClient;
use lb_zone_sdk::key_management_system_service::keys::{Ed25519Key, ZkPublicKey};
use lb_zone_sdk::node_types::{ChannelId, Inscription};
use lb_zone_sdk::sequencer::{
    Error, Event, FinalizedOp, SequencerChannelView, SequencerConfig, ZoneSequencer,
};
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

const PAUSE_MS: u64 = 5_000;
const SENT_KEEP: usize = 1024;
const INBOX: usize = 1024;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Setup {
    node: String,
    channel: String,
    funding: ZkPublicKey,
    #[serde(default = "default_fee")]
    max_tx_fee: u64,
    #[serde(default = "default_unmined")]
    unmined: usize,
    hunt: PathBuf,
    organiser_key: PathBuf,
    channel_key: PathBuf,
    state: PathBuf,
    logosctl: Vec<String>,
    delivery: Value,
    #[serde(default)]
    limits: Limits,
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

struct Service {
    relay: Relay,
    sequencer: ZoneSequencer<NodeHttpClient>,
    store: Store,
    delivery: Delivery,
    board_topic: String,
    inbox: Sender<Mail>,
    ready: bool,
    settled: bool,
    dirty: bool,
    sending: bool,
    post_at: u64,
    send_at: u64,
    sent: VecDeque<(String, usize)>,
    view: Receiver<SequencerChannelView>,
    max_unmined: usize,
    dropped: BTreeMap<&'static str, u64>,
}

fn secret(path: &Path) -> Result<[u8; 32], Failure> {
    let explain = |e: &dyn std::fmt::Display| format!("{}: {e}", path.display());
    let mode = std::fs::metadata(path).map_err(|e| explain(&e))?;
    if mode.permissions().mode() & 0o077 != 0 {
        return Err(explain(&"other users can read this key, use chmod 600").into());
    }
    let text = std::fs::read_to_string(path).map_err(|e| explain(&e))?;
    bytes32(text.trim()).map_err(|_| explain(&"expected 32 bytes of hex").into())
}

impl Store {
    fn open(dir: &Path, channel: &str) -> Result<Self, Failure> {
        std::fs::create_dir_all(dir)?;
        let lock = File::create(dir.join(format!("{channel}.lock")))?;
        lock.try_lock()
            .map_err(|_| "another relay is using this state folder")?;
        Ok(Self {
            path: dir.join(format!("{channel}.json")),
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

    fn on_event(&mut self, event: Event) -> Result<(), Failure> {
        match event {
            Event::Ready => {
                println!("channel ready");
                self.ready = true;
                self.settled = false;
            }
            Event::BlocksProcessed { finalized, .. } => {
                self.post_at = 0;
                for op in finalized.iter().flat_map(|tx| &tx.ops) {
                    let FinalizedOp::Inscription(info) = op else {
                        continue;
                    };
                    self.dirty = true;
                    let id = hex::encode(info.this_msg.as_ref());
                    if let Some(entry) = self.relay.finalized(&info.payload)? {
                        println!(
                            "finalized {} player={} found={} place={}",
                            &id[..8],
                            short(&entry.claim.player),
                            entry.claim.found,
                            entry.place
                        );
                    } else {
                        println!("finalized {}", &id[..8]);
                    }
                }
                if self.ready
                    && let Some(view) = self.sequencer.channel_history()
                {
                    let payloads = view.iter().filter_map(|tx| tx.inscription());
                    self.relay.view(payloads.map(|info| &info.payload[..]));
                    self.settled = true;
                }
            }
            Event::TurnNotification { .. } => {}
        }
        Ok(())
    }

    fn on_mail(&mut self, mail: Mail) {
        match mail {
            Mail::Link(state) => println!("delivery: {state}"),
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
                    entry.claim.found,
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

    async fn post(&mut self) -> Result<(), Failure> {
        while self.settled
            && self.sequencer.is_connected()
            && now_ms() >= self.post_at
            && self.unmined() < self.max_unmined
            && let Some(post) = self.relay.next(now_ms())
        {
            self.save();
            let data = Inscription::new_unchecked(post.bytes().to_vec());
            match self.sequencer.handle().publish(data).await {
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
                    self.post_at = now_ms() + PAUSE_MS;
                }
                Err(error) => return Err(error.into()),
            }
        }
        Ok(())
    }

    fn tell(&mut self) {
        let now = now_ms();
        if self.sending || !self.settled || now < self.send_at {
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

pub async fn run(file: &str) -> Result<(), Failure> {
    let setup: Setup = serde_json::from_str(&std::fs::read_to_string(file)?)?;
    if setup.logosctl.is_empty() {
        return Err("logosctl must name the program to run".into());
    }
    let (hunt, organiser) = open_hunt(&std::fs::read_to_string(&setup.hunt)?)
        .ok_or("the hunt is not signed by its organiser")?;
    let key = ed25519_dalek::SigningKey::from_bytes(&secret(&setup.organiser_key)?);
    if wire::public_hex(&key) != organiser {
        return Err("the organiser key did not sign this hunt".into());
    }
    let signer = Ed25519Key::from_bytes(&secret(&setup.channel_key)?);
    let signer_name = hex::encode(signer.public_key().to_bytes());
    let channel_id = ChannelId::from(bytes32(&setup.channel)?);
    let store = Store::open(&setup.state, &setup.channel)?;
    let world = hunt.world.clone();
    let mut relay = Relay::new(hunt, key, setup.limits);
    if let Some(saved) = store.load()? {
        relay.restore(&saved)?;
        println!("restored {} waiting claims", relay.waiting());
    }
    let mut config = SequencerConfig::new(funding(setup.funding, setup.max_tx_fee));
    config.backfill_batch_slots = 100_000;
    let sequencer =
        ZoneSequencer::init_with_config(channel_id, signer, node(&setup.node)?, config, None);
    let view = sequencer.subscribe_channel_view();
    let mined_view = view.clone();
    let delivery = Delivery {
        command: setup.logosctl,
        config: setup.delivery.to_string(),
    };
    let (inbox, mut mail) = channel(INBOX);
    let claims = wire::topic(&world, "claims");
    tokio::spawn(delivery.clone().listen(claims, inbox.clone()));
    let mut service = Service {
        relay,
        sequencer,
        store,
        delivery,
        board_topic: wire::topic(&world, "board"),
        inbox,
        ready: false,
        settled: false,
        dirty: false,
        sending: false,
        post_at: 0,
        send_at: 0,
        sent: VecDeque::new(),
        view: mined_view,
        max_unmined: setup.unmined,
        dropped: BTreeMap::new(),
    };
    let mut tick = tokio::time::interval(Duration::from_secs(1));
    let mut stop = signal(SignalKind::terminate())?;
    let mut interrupt = signal(SignalKind::interrupt())?;
    loop {
        tokio::select! {
            event = service.sequencer.next_event() => service.on_event(event)?,
            Some(mail) = mail.recv() => service.on_mail(mail),
            _ = tick.tick() => service.save(),
            _ = stop.recv() => break,
            _ = interrupt.recv() => break,
        }
        let barred = {
            let view = view.borrow();
            view.channel.is_some() && view.own_key_index.is_none()
        };
        if barred {
            return Err(format!("key {signer_name} may not post to this channel").into());
        }
        service.post().await?;
        service.tell();
    }
    service.save();
    println!("stopped with {} waiting claims", service.relay.waiting());
    Ok(())
}
