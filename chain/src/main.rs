mod claim;
mod judge;
mod mail;

use glassworks_net::hunt::{Answer, Hunt};
use glassworks_net::relay::Board;
use glassworks_net::session::open_hunt;
use lb_core::mantle::ops::OpRef;
use lb_zone_sdk::adapter::{Node, NodeHttpClient};
use lb_zone_sdk::key_management_system_service::keys::{Ed25519Key, ZkPublicKey};
use lb_zone_sdk::node_types::{ChannelId, Inscription};
use lb_zone_sdk::sequencer::{
    Error, Event, FinalizedOp, FundingConfig, SequencerConfig, ZoneSequencer,
};
use lb_zone_sdk::{CommonHttpClient, Slot};
use std::collections::VecDeque;
use std::time::Duration;

type Failure = Box<dyn std::error::Error>;

const TIME_LIMIT: Duration = Duration::from_secs(600);

const USAGE: &str = "usage:
  glassworks-chain post <node-url> <channel-hex> <signing-seed-hex> <funding-pk-hex> <file>...
  glassworks-chain read <node-url> <hunt.json> <answer-file> <from-slot>
  glassworks-chain judge <config.json>
  glassworks-chain claim <node-url> <player-dir> <wallet-pk-hex> [--again]   (claim on stdin; exit 0 final, 2 nothing spent, 3 sent but not final)";

fn bytes32(text: &str) -> Result<[u8; 32], Failure> {
    Ok(hex::decode(text)?
        .try_into()
        .map_err(|_| "expected 32 bytes of hex")?)
}

fn node(url: &str) -> Result<NodeHttpClient, Failure> {
    Ok(NodeHttpClient::new(
        CommonHttpClient::new(None),
        url.parse()?,
    ))
}

fn funding(funding_pk: ZkPublicKey, max_tx_fee: u64) -> FundingConfig {
    FundingConfig {
        funding_pk,
        change_pk: None,
        max_tx_fee: max_tx_fee.into(),
        priority_fee_percent: FundingConfig::DEFAULT_PRIORITY_FEE_PERCENT,
    }
}

async fn post(
    url: &str,
    channel: ChannelId,
    key: Ed25519Key,
    funding_pk: ZkPublicKey,
    files: &[&str],
) -> Result<(), Failure> {
    let mut queue = Vec::new();
    for file in files {
        let data = std::fs::read_to_string(file)?.trim().as_bytes().to_vec();
        queue.push(Inscription::new_unchecked(data));
    }
    let mut waiting = queue.len();
    let mut queue = VecDeque::from(queue);
    let mut sent = Vec::new();
    let mut config = SequencerConfig::new(funding(funding_pk, 1_000_000_000));
    config.backfill_batch_slots = 100_000;
    let node = node(url)?;
    node.consensus_info().await?;
    let signer = hex::encode(key.public_key().to_bytes());
    let mut sequencer = ZoneSequencer::init_with_config(channel, key, node, config, None);
    let view = sequencer.subscribe_channel_view();
    let mut ready = false;
    while waiting > 0 {
        let event = sequencer.next_event().await;
        let barred = {
            let view = view.borrow();
            view.channel.is_some() && view.own_key_index.is_none()
        };
        match event {
            Event::Ready => ready = true,
            Event::BlocksProcessed { finalized, .. } => {
                for op in finalized.iter().flat_map(|tx| &tx.ops) {
                    if let FinalizedOp::Inscription(info) = op
                        && sent.contains(&info.this_msg)
                    {
                        println!("finalized {}", hex::encode(info.this_msg.as_ref()));
                        waiting -= 1;
                    }
                }
            }
            Event::TurnNotification { .. } => {}
        }
        if barred && waiting > 0 {
            return Err(format!(
                "key {signer} may not post to this channel; {waiting} of {} not finalized",
                files.len()
            )
            .into());
        }
        while ready && let Some(data) = queue.front() {
            match sequencer.handle().publish(data.clone()).await {
                Ok((result, _)) => {
                    let id = result.tx.inscription().this_msg;
                    println!("queued {}", hex::encode(id.as_ref()));
                    sent.push(id);
                    queue.pop_front();
                }
                Err(error @ (Error::Network(_) | Error::Unavailable { .. })) => {
                    eprintln!("will retry: {error}");
                    break;
                }
                Err(error) => return Err(error.into()),
            }
        }
    }
    Ok(())
}

async fn finalized(
    node: &NodeHttpClient,
    from: u64,
    mut each: impl FnMut(&[u8]),
) -> Result<u64, Failure> {
    let lib_slot = node
        .consensus_info()
        .await?
        .cryptarchia_info
        .lib_slot
        .into_inner();
    let mut start = from;
    while start <= lib_slot {
        let end = lib_slot.min(start.saturating_add(999));
        let blocks = node
            .immutable_blocks(Slot::new(start), Slot::new(end))
            .await?;
        for block in blocks {
            for tx in &block.transactions {
                for op in tx.op_refs() {
                    if let OpRef::ChannelInscribe(inscribe) = op {
                        each(&inscribe.inscription);
                    }
                }
            }
        }
        start = end + 1;
    }
    Ok(start)
}

fn read_answer(path: &str, hunt: &Hunt) -> Result<Answer, Failure> {
    let answer: Answer = serde_json::from_str(&std::fs::read_to_string(path)?)?;
    if !answer.fits(hunt) {
        return Err("this answer does not belong to this hunt".into());
    }
    Ok(answer)
}

async fn read(url: &str, hunt: &str, answer: &str, from: u64) -> Result<(), Failure> {
    let (hunt, _) = open_hunt(&std::fs::read_to_string(hunt)?)
        .ok_or("the hunt is not signed by its organiser")?;
    let answer = read_answer(answer, &hunt)?;
    let mut board = Board::default();
    finalized(&node(url)?, from, |data| {
        let Some(claim) = hunt.judge(data) else {
            return;
        };
        let found = answer.wins(&claim);
        if let Some(entry) = board.add(claim, found) {
            let verdict = if entry.found {
                format!("FOUND place={}", entry.place)
            } else {
                format!("not-the-treasure no={}", entry.place)
            };
            println!("claim player={} {verdict}", entry.claim.player);
        }
    })
    .await?;
    Ok(())
}

#[tokio::main]
async fn main() -> Result<(), Failure> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    match args.as_slice() {
        ["post", url, channel, seed, funding, files @ ..] if !files.is_empty() => {
            let funding: ZkPublicKey = serde_json::from_value((*funding).into())?;
            let key = Ed25519Key::from_bytes(&bytes32(seed)?);
            let channel = ChannelId::from(bytes32(channel)?);
            tokio::time::timeout(TIME_LIMIT, post(url, channel, key, funding, files))
                .await
                .map_err(|_| {
                    format!(
                        "gave up after {} s; a queued post without a finalized line may still land",
                        TIME_LIMIT.as_secs()
                    )
                })??;
        }
        ["read", url, hunt, answer, from] => {
            tokio::time::timeout(TIME_LIMIT, read(url, hunt, answer, from.parse()?))
                .await
                .map_err(|_| format!("gave up after {} s", TIME_LIMIT.as_secs()))??;
        }
        ["judge", config] => judge::run(config).await?,
        ["claim", url, dir, wallet, rest @ ..] if rest.is_empty() || rest == ["--again"] => {
            let mut bytes = Vec::new();
            std::io::Read::read_to_end(&mut std::io::stdin(), &mut bytes)?;
            let bytes = bytes.trim_ascii().to_vec();
            if let Err(failed) = claim::run(url, dir, wallet, !rest.is_empty(), bytes).await {
                let (code, why) = match failed {
                    claim::Failed::Unspent(why) => (2, why),
                    claim::Failed::Unconfirmed(why) => (3, why),
                };
                eprintln!("{why}");
                std::process::exit(code);
            }
        }
        _ => return Err(USAGE.into()),
    }
    Ok(())
}
