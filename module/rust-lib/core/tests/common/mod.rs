#![allow(dead_code)]
use glassworks_net::pay::{Call, Payer};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};

pub const WALLET: &str = "0300000000000000000000000000000000000000000000000000000000000000";
pub const NOTE: &str = "0101010101010101010101010101010101010101010101010101010101010101";

#[derive(Default)]
pub struct Chain {
    pub notes: BTreeMap<String, u64>,
    pub channels: BTreeMap<String, (String, u64, String)>,
    pub pool: Vec<Value>,
    pub blocks: BTreeMap<u64, Vec<Value>>,
    pub funded: u32,
    pub submitted: u32,
    pub slot: u64,
    pub lib: u64,
    pub fee: u64,
    pub down: bool,
    pub wallet_lags: bool,
}

pub fn channel_of(tx: &Value) -> String {
    tx["mantle_tx"]["ops"][0]["payload"]["channel_id"]
        .as_str()
        .unwrap()
        .to_owned()
}

pub fn change_id(tx: &Value) -> String {
    use sha2::{Digest, Sha256};
    hex::encode(Sha256::digest(
        tx["mantle_tx"]["ops"][1].to_string().as_bytes(),
    ))
}

pub fn signer_of(tx: &Value) -> String {
    tx["mantle_tx"]["ops"][0]["payload"]["signer"]
        .as_str()
        .unwrap()
        .to_owned()
}

impl Chain {
    pub fn mine(&mut self) {
        self.slot += 1;
        self.blocks.entry(self.slot).or_default();
        let mut waiting = std::mem::take(&mut self.pool);
        loop {
            let before = waiting.len();
            let mut later = Vec::new();
            for tx in waiting {
                let channel = channel_of(&tx);
                if self.channels.contains_key(&channel) {
                    continue;
                }
                let transfer = tx["mantle_tx"]["ops"][1]["payload"].clone();
                let input = transfer["inputs"][0].as_str().unwrap().to_owned();
                if self.notes.remove(&input).is_some() {
                    let left = transfer["outputs"][0]["value"].as_u64().unwrap();
                    self.notes.insert(change_id(&tx), left);
                    self.blocks.entry(self.slot).or_default().push(tx.clone());
                    let message =
                        glassworks_net::post::message_id(&tx["mantle_tx"]["ops"][0]).unwrap();
                    self.channels
                        .insert(channel, (signer_of(&tx), self.slot, hex::encode(message)));
                } else {
                    later.push(tx);
                }
            }
            waiting = later;
            if waiting.len() == before {
                break;
            }
        }
        self.pool = waiting;
    }

    pub fn balance(&self) -> u64 {
        self.notes.values().sum()
    }

    fn answer(&mut self, method: &str, args: &Value) -> Result<Value, String> {
        if self.down {
            return Err("The node is not running.".into());
        }
        Ok(match method {
            "get_cryptarchia_info" => {
                json!({"mode": "Online", "slot": self.slot, "lib_slot": self.lib})
            }
            "wallet_get_known_addresses" => json!([WALLET]),
            "wallet_get_balance" => json!(self.balance().to_string()),
            "wallet_get_notes" => {
                let notes: Vec<Value> = if self.wallet_lags {
                    Vec::new()
                } else {
                    self.notes
                        .iter()
                        .map(|(id, value)| json!({"id": id, "value": value.to_string()}))
                        .collect()
                };
                json!({ "notes": notes })
            }
            "wallet_fund_tx" => {
                self.funded += 1;
                let request: Value = serde_json::from_str(args[0].as_str().unwrap()).unwrap();
                let (id, value) = self.notes.iter().next().ok_or("Insufficient funds")?;
                json!({"funded_tx": {"ops": [request["tx_builder"]["mantle_tx"]["ops"][0],
                    {"opcode": 0, "payload": {"inputs": [id], "outputs": [{"value": value - self.fee, "pk": WALLET}]}}]},
                    "transfer_proof": {"ZkSig": {}}})
            }
            "submit_signed_transaction" => {
                self.submitted += 1;
                self.pool
                    .push(serde_json::from_str(args[0].as_str().unwrap()).unwrap());
                json!("hash")
            }
            "get_channel_state" => {
                let id = args[0].as_str().unwrap_or_default();
                match self.channels.get(id) {
                    Some((key, slot, message)) => {
                        json!({"accredited_keys": [key], "tip_slot": slot,
                        "tip_message": message, "configuration_threshold": 1})
                    }
                    None => return Err(format!("No channel found for id ChannelId({id})")),
                }
            }
            "get_blocks" => {
                let (from, to) = (args[0].as_u64().unwrap(), args[1].as_u64().unwrap());
                let last = to.min(self.lib);
                let blocks = if from > last {
                    Vec::new()
                } else {
                    self.blocks
                        .range(from..=last)
                        .map(|(slot, txs)| json!({"header": {"slot": slot}, "transactions": txs}))
                        .collect()
                };
                json!(blocks)
            }
            _ => return Err(format!("unknown method {method}")),
        })
    }
}

pub fn folder(name: &str) -> PathBuf {
    let dir = std::env::temp_dir().join(format!("review-pay-{}-{name}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir).unwrap();
    dir
}

pub fn chain() -> Arc<Mutex<Chain>> {
    Arc::new(Mutex::new(Chain {
        notes: BTreeMap::from([(NOTE.to_owned(), 50_000)]),
        fee: 1700,
        ..Chain::default()
    }))
}

pub fn call(chain: &Arc<Mutex<Chain>>) -> Call {
    let chain = Arc::clone(chain);
    Box::new(move |method: &str, args: Value| chain.lock().unwrap().answer(method, &args))
}

pub fn payer(chain: &Arc<Mutex<Chain>>, path: &PathBuf) -> Payer {
    Payer::open(path.clone(), call(chain)).unwrap()
}
