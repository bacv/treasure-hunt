use crate::{Failure, bytes32, finalized, funding, node};
use glassworks_net::wire::{self, Body};
use lb_zone_sdk::adapter::{Node, NodeHttpClient};
use lb_zone_sdk::key_management_system_service::keys::{Ed25519Key, ZkPublicKey};
use lb_zone_sdk::node_types::{ChannelId, Inscription};
use lb_zone_sdk::sequencer::{Event, SequencerConfig, ZoneSequencer};
use serde_json::{Value, json};
use std::fs::File;
use std::io::{Read, Write};
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::time::Duration;
use tokio::time::{sleep, timeout};

const READY_LIMIT: Duration = Duration::from_secs(120);
const FINAL_LIMIT: Duration = Duration::from_secs(1800);
const POLL: Duration = Duration::from_secs(5);
const MAX_FEE: u64 = 1_000_000_000;

pub enum Failed {
    Unspent(String),
    Unconfirmed(String),
}

fn unspent(error: impl std::fmt::Display) -> Failed {
    Failed::Unspent(error.to_string())
}

fn create(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let fresh = path.with_extension("new");
    let mut file = File::options()
        .write(true)
        .create(true)
        .truncate(true)
        .mode(0o600)
        .open(&fresh)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    std::fs::rename(fresh, path)
}

fn key(dir: &Path, name: &str) -> Result<[u8; 32], Failure> {
    let path = dir.join(name);
    if let Ok(text) = std::fs::read_to_string(&path) {
        return bytes32(text.trim());
    }
    let mut bytes = [0u8; 32];
    File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    create(&path, hex::encode(bytes).as_bytes())?;
    Ok(bytes)
}

struct Ledger {
    path: PathBuf,
    claims: Value,
}

impl Ledger {
    fn open(dir: &Path) -> Result<Self, Failure> {
        let path = dir.join("claims.json");
        let claims = match std::fs::read(&path) {
            Ok(bytes) => serde_json::from_slice(&bytes)?,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => json!({}),
            Err(e) => return Err(e.into()),
        };
        Ok(Self { path, claims })
    }

    fn set(&mut self, id: &str, entry: Option<Value>) -> std::io::Result<()> {
        if let Some(claims) = self.claims.as_object_mut() {
            match entry {
                Some(entry) => claims.insert(id.to_owned(), entry),
                None => claims.remove(id),
            };
        }
        create(&self.path, self.claims.to_string().as_bytes())
    }
}

async fn on_chain(node: &NodeHttpClient, from: u64, claim: &[u8]) -> Result<bool, Failure> {
    let mut found = false;
    finalized(node, from, |data| found |= data == claim).await?;
    Ok(found)
}

async fn wait_final(node: &NodeHttpClient, from: u64, claim: &[u8]) -> Result<(), Failed> {
    timeout(FINAL_LIMIT, async {
        while !matches!(on_chain(node, from, claim).await, Ok(true)) {
            sleep(POLL).await;
        }
    })
    .await
    .map_err(|_| Failed::Unconfirmed("not final in time; it may still land".into()))
}

pub async fn run(
    url: &str,
    dir: &str,
    funding_pk: &str,
    again: bool,
    claim: Vec<u8>,
) -> Result<(), Failed> {
    if !matches!(wire::open(&claim), Some((_, Body::Claim { .. }))) {
        return Err(unspent("this is not a signed claim"));
    }
    let dir = Path::new(dir);
    std::fs::create_dir_all(dir).map_err(unspent)?;
    let lock = File::create(dir.join("lock")).map_err(unspent)?;
    lock.lock().map_err(unspent)?;
    let funding_pk: ZkPublicKey = serde_json::from_value(funding_pk.into())
        .map_err(|_| unspent("the wallet key is not valid"))?;
    let node = node(url).map_err(unspent)?;
    let info = node
        .consensus_info()
        .await
        .map_err(|_| unspent(format!("no blockchain node answers at {url}")))?;
    let mut ledger = Ledger::open(dir).map_err(unspent)?;
    let id = hex::encode(wire::tagged(b"glassworks/paid/v1", &[&claim]));
    if let Some(from) = ledger.claims[&id]["from"].as_u64() {
        if ledger.claims[&id]["final"] == true
            || on_chain(&node, from, &claim).await.unwrap_or(false)
        {
            println!("already on the chain");
            return ledger
                .set(&id, Some(json!({"from": from, "final": true})))
                .map_err(unspent);
        }
        if !again {
            println!("sent before; waiting, not paying twice");
            wait_final(&node, from, &claim).await?;
            return ledger
                .set(&id, Some(json!({"from": from, "final": true})))
                .map_err(unspent);
        }
    }
    if serde_json::to_value(&info.cryptarchia_info.state).ok() != Some(json!("Online")) {
        return Err(unspent("the blockchain node is still syncing"));
    }
    let from = info.cryptarchia_info.lib_slot.into_inner();
    let channel = ChannelId::from(key(dir, "channel.id").map_err(unspent)?);
    let signer = Ed25519Key::from_bytes(&key(dir, "channel.key").map_err(unspent)?);
    let mut config = SequencerConfig::new(funding(funding_pk, MAX_FEE));
    config.backfill_batch_slots = 100_000;
    let mut sequencer =
        ZoneSequencer::init_with_config(channel, signer, node.clone(), config, None);
    timeout(READY_LIMIT, async {
        while !matches!(sequencer.next_event().await, Event::Ready) {}
        while !matches!(sequencer.next_event().await, Event::BlocksProcessed { .. }) {}
    })
    .await
    .map_err(|_| unspent("the blockchain node did not become ready"))?;
    ledger
        .set(&id, Some(json!({"from": from, "final": false})))
        .map_err(unspent)?;
    let data = Inscription::new_unchecked(claim.clone());
    if let Err(error) = sequencer.handle().publish(data).await {
        ledger.set(&id, None).map_err(unspent)?;
        return Err(unspent(format!(
            "the node refused the transaction (funds?): {error}"
        )));
    }
    println!("sent, waiting until it is final");
    tokio::select! {
        done = wait_final(&node, from, &claim) => done?,
        () = async {
            loop {
                sequencer.next_event().await;
            }
        } => {}
    }
    ledger
        .set(&id, Some(json!({"from": from, "final": true})))
        .map_err(|e| Failed::Unconfirmed(e.to_string()))?;
    println!("final");
    Ok(())
}
