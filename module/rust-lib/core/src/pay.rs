use crate::post::{message_id, tx_hash, Post};
use crate::session::write_private;
use serde_json::{json, Value};
use std::collections::{BTreeMap, VecDeque};
use std::io::Read;
use std::path::PathBuf;

pub const MAX_FEE: u64 = 10_000;
const GONE: u32 = 12;
const TRIES: u32 = 100;
const BLIND_SLOTS: u64 = 120;
const PAGE_SLOTS: u64 = 600;
const PAGES: u32 = 5;

pub type Call = Box<dyn Fn(&str, Value) -> Result<Value, String> + Send>;

#[derive(Debug, Clone, PartialEq)]
pub enum Event {
    Paid { item: String, fee: u64 },
    Final { item: String },
    Unsent { item: String, why: String },
    Waiting { item: String, why: String },
}

enum Refused {
    Syncing(String),
    Later(String),
    Never(String),
}

fn refused(why: String) -> Refused {
    if why.contains("syncing") {
        Refused::Syncing(why)
    } else if why.contains("does not answer") || why.contains("timeout") {
        Refused::Later(why)
    } else {
        Refused::Never(why)
    }
}

impl From<&str> for Refused {
    fn from(why: &str) -> Self {
        Self::Never(why.to_owned())
    }
}

impl From<String> for Refused {
    fn from(why: String) -> Self {
        Self::Never(why)
    }
}

enum Channel {
    Free,
    Ours(u64, bool),
    Taken(u64),
}

struct Look {
    first: u64,
    last: u64,
    tip: u64,
}

pub struct Payer {
    call: Call,
    path: PathBuf,
    paid: BTreeMap<String, Value>,
    queue: VecDeque<(String, Vec<u8>)>,
    tries: u32,
    said: Option<(String, String)>,
    looks: BTreeMap<String, Look>,
}

fn decoded(value: Value) -> Value {
    match &value {
        Value::String(text) if text.starts_with(['{', '[']) => {
            serde_json::from_str(text).unwrap_or(value)
        }
        _ => value,
    }
}

fn number(value: &Value) -> Option<u64> {
    value
        .as_u64()
        .or_else(|| value.as_str().and_then(|text| text.parse().ok()))
}

impl Payer {
    pub fn open(path: PathBuf, call: Call) -> std::io::Result<Self> {
        let mut damaged = false;
        let paid: BTreeMap<String, Value> = match std::fs::read(&path) {
            Ok(bytes) => serde_json::from_slice(&bytes).or_else(|error| {
                eprintln!("treasure_hunt: the payments file is damaged: {error}");
                damaged = true;
                std::fs::rename(&path, path.with_extension("damaged"))?;
                let before = std::fs::read(path.with_extension("before")).unwrap_or_default();
                Ok::<_, std::io::Error>(serde_json::from_slice(&before).unwrap_or_default())
            })?,
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => BTreeMap::new(),
            Err(error) => return Err(error),
        };
        let queue: Vec<(String, String)> = std::fs::read(path.with_extension("queue"))
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        let saved = queue.len();
        let queue: VecDeque<_> = queue
            .into_iter()
            .filter(|(item, _)| !damaged && !paid.contains_key(item))
            .filter_map(|(item, claim)| Some((item, hex::decode(claim).ok()?)))
            .collect();
        let stale = queue.len() < saved;
        let payer = Self {
            call,
            path,
            paid,
            queue,
            tries: 0,
            said: None,
            looks: BTreeMap::new(),
        };
        if stale {
            payer.save_queue();
        }
        if damaged {
            payer.save()?;
        }
        Ok(payer)
    }

    pub fn knows(&self, item: &str) -> bool {
        self.paid.contains_key(item)
    }

    pub fn waits(&self, item: &str) -> bool {
        self.queue.iter().any(|(queued, _)| queued == item)
    }

    pub fn settled(&self) -> Vec<String> {
        self.paid
            .iter()
            .filter(|(_, one)| one["final"] == true)
            .map(|(item, _)| item.clone())
            .collect()
    }

    pub fn order(&mut self, item: String, claim: Vec<u8>) {
        if !self.knows(&item) && !self.waits(&item) {
            self.queue.push_back((item, claim));
            self.save_queue();
        }
    }

    fn next(&mut self) {
        self.tries = 0;
        self.said = None;
        self.save_queue();
    }

    fn save_queue(&self) {
        let queue: Vec<(&String, String)> = self
            .queue
            .iter()
            .map(|(item, claim)| (item, hex::encode(claim)))
            .collect();
        let path = self.path.with_extension("queue");
        if let Err(error) = write_private(&path, json!(queue).to_string().as_bytes()) {
            eprintln!("treasure_hunt: cannot save the waiting claims: {error}");
        }
    }

    fn ask(&self, method: &str, args: Value) -> Result<Value, String> {
        (self.call)(method, args).map(decoded)
    }

    fn save(&self) -> std::io::Result<()> {
        let before = self.path.with_extension("before");
        let _ = std::fs::remove_file(&before);
        let _ = std::fs::hard_link(&self.path, before);
        write_private(&self.path, json!(self.paid).to_string().as_bytes())
    }

    fn wallet(&self) -> Result<(String, u64), String> {
        let known = self.ask("wallet_get_known_addresses", json!([]))?;
        let mut best: Option<(String, u64)> = None;
        for address in known.as_array().into_iter().flatten() {
            let Some(address) = address.as_str() else {
                continue;
            };
            let balance = self
                .ask("wallet_get_balance", json!([address]))
                .or_else(|why| {
                    if why.contains("Unknown wallet") {
                        Ok(json!(0))
                    } else {
                        Err(why)
                    }
                })
                .map(|balance| number(&balance).unwrap_or(0))?;
            if best.as_ref().is_none_or(|(_, most)| balance > *most) {
                best = Some((address.to_owned(), balance));
            }
        }
        best.ok_or_else(|| "the node has no wallet".to_owned())
    }

    fn ready(&self) -> Result<Value, String> {
        let info = self.ask("get_cryptarchia_info", json!([]))?;
        if info["mode"] == "Online" {
            Ok(info)
        } else {
            Err("the blockchain node is still syncing".to_owned())
        }
    }

    pub fn quote(&self) -> Result<Value, String> {
        self.ready()?;
        let (_, balance) = self.wallet()?;
        let last = self.paid.values().filter_map(|one| one["fee"].as_u64());
        Ok(json!({"balance": balance, "limit": MAX_FEE, "last": last.max()}))
    }

    fn notes(&self, wallet: &str) -> Result<BTreeMap<String, u64>, String> {
        let notes = self.ask("wallet_get_notes", json!([wallet, ""]))?;
        let notes = notes["notes"]
            .as_array()
            .ok_or("the wallet did not list its money")?;
        Ok(notes
            .iter()
            .filter_map(|note| Some((note["id"].as_str()?.to_owned(), number(&note["value"])?)))
            .collect())
    }

    fn pay(&mut self, item: &str, claim: &[u8]) -> Result<u64, Refused> {
        let info = self.ready().map_err(refused)?;
        let from = number(&info["slot"])
            .unwrap_or(0)
            .saturating_sub(BLIND_SLOTS);
        let (wallet, balance) = self.wallet().map_err(refused)?;
        if balance == 0 {
            return Err("your wallet is empty".into());
        }
        let notes = self.notes(&wallet).map_err(refused)?;
        let mut seed = [0u8; 32];
        std::fs::File::open("/dev/urandom")
            .and_then(|mut source| source.read_exact(&mut seed))
            .map_err(|error| error.to_string())?;
        let post = Post::new(claim, seed, &wallet);
        let request = post.fund_request(MAX_FEE).to_string();
        let funded = self
            .ask("wallet_fund_tx", json!([request]))
            .map_err(|why| {
                if balance < MAX_FEE && why.contains("enough funds") {
                    Refused::Never(why)
                } else {
                    Refused::Later(why)
                }
            })?;
        let tx = post.sign(&funded)?;
        let transfer = &tx["mantle_tx"]["ops"][1]["payload"];
        let mut spent = 0u64;
        let mut inputs = Vec::new();
        for input in transfer["inputs"].as_array().into_iter().flatten() {
            let id = input.as_str().unwrap_or_default();
            let value = notes
                .get(id)
                .ok_or_else(|| Refused::Later("the wallet pays with unknown money".into()))?;
            spent = spent.saturating_add(*value);
            inputs.push(id.to_owned());
        }
        let back = transfer["outputs"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|output| output["value"].as_u64())
            .fold(0u64, u64::saturating_add);
        let fee = spent.checked_sub(back).ok_or("the fee makes no sense")?;
        if fee > MAX_FEE {
            return Err(format!("the fee would be {fee}, more than {MAX_FEE}").into());
        }
        let hash = tx_hash(&tx["mantle_tx"]).map(hex::encode);
        self.paid.insert(
            item.to_owned(),
            json!({"channel": post.channel(), "wallet": wallet, "inputs": inputs, "fee": fee,
                "hash": hash, "tx": tx.to_string(), "from": from}),
        );
        if let Err(error) = self.save() {
            self.paid.remove(item);
            return Err(format!("cannot save the payment: {error}").into());
        }
        self.submit(item);
        Ok(fee)
    }

    fn submit(&self, item: &str) {
        if let Err(error) = self.ask("submit_signed_transaction", json!([self.paid[item]["tx"]])) {
            eprintln!("treasure_hunt: the node did not take a claim: {error}");
        }
    }

    fn channel(&self, op: &Value) -> Option<Channel> {
        let payload = &op["payload"];
        let ours = hex::encode(message_id(op)?);
        let state = match self.ask("get_channel_state", json!([payload["channel_id"]])) {
            Ok(state) => state,
            Err(error) if error.starts_with("No channel found") => return Some(Channel::Free),
            Err(_) => return None,
        };
        let tip = state["tip_message"].as_str()?;
        let slot = number(&state["tip_slot"])?;
        let keys = state["accredited_keys"].as_array();
        let allowed = keys.is_some_and(|keys| keys.as_slice() == [payload["signer"].clone()]);
        if tip.eq_ignore_ascii_case(&ours) {
            return Some(Channel::Ours(slot, !allowed));
        }
        keys?;
        let unused = tip.bytes().all(|c| c == b'0');
        Some(if unused && allowed {
            Channel::Free
        } else {
            Channel::Taken(slot)
        })
    }

    fn landed(&mut self, item: &str, op: &Value, last_final: u64) -> Option<bool> {
        let mut from = self.paid[item]["from"].as_u64()?;
        for _ in 0..PAGES {
            if from > last_final {
                return self.paid[item]["looked"].as_bool()?.then_some(false);
            }
            let to = last_final.min(from + PAGE_SLOTS - 1);
            let blocks = self.ask("get_blocks", json!([from, to])).ok()?;
            let blocks = blocks.as_array()?;
            let found = blocks
                .iter()
                .flat_map(|block| block["transactions"].as_array().into_iter().flatten())
                .flat_map(|tx| tx["mantle_tx"]["ops"].as_array().into_iter().flatten())
                .any(|one| one["payload"] == op["payload"]);
            if found {
                return Some(true);
            }
            from = to + 1;
            let one = self.paid.get_mut(item)?;
            one["from"] = json!(from);
            if !blocks.is_empty() {
                one["looked"] = json!(true);
            }
        }
        None
    }

    fn follow(&mut self, item: &str, tip: u64, last_final: u64) -> Option<Event> {
        let mut one = self.paid[item].clone();
        let tx: Value = serde_json::from_str(one["tx"].as_str()?).ok()?;
        let op = &tx["mantle_tx"]["ops"][0];
        if one["from"].is_null() {
            one["from"] = json!(0);
        }
        let look = self.looks.remove(item);
        let taken = match self.channel(op)? {
            Channel::Ours(slot, shared) => {
                let first = look
                    .filter(|_| shared)
                    .filter(|look| tip.saturating_sub(look.tip) <= BLIND_SLOTS)
                    .filter(|look| slot == look.last || slot > look.tip)
                    .map_or(slot, |look| look.first.min(slot));
                one["seen"] = json!(one["seen"].as_u64().unwrap_or(tip));
                one["gone"] = json!(0);
                one["missing"] = Value::Null;
                one["taken"] = Value::Null;
                let done = last_final >= first;
                if done {
                    one["final"] = json!(true);
                    one["tx"] = Value::Null;
                } else {
                    let last = slot;
                    self.looks
                        .insert(item.to_owned(), Look { first, last, tip });
                }
                self.paid.insert(item.to_owned(), one);
                return done.then(|| Event::Final {
                    item: item.to_owned(),
                });
            }
            Channel::Taken(slot) => {
                let since = one["taken"].as_u64().unwrap_or(tip);
                one["taken"] = json!(since);
                if last_final < slot.min(since) {
                    one["seen"] = Value::Null;
                    one["gone"] = json!(0);
                    one["missing"] = Value::Null;
                    self.paid.insert(item.to_owned(), one);
                    return None;
                }
                true
            }
            Channel::Free => {
                one["taken"] = Value::Null;
                false
            }
        };
        one["seen"] = Value::Null;
        let notes = self.notes(one["wallet"].as_str()?).ok()?;
        let inputs = one["inputs"].as_array()?;
        let payable = inputs
            .iter()
            .all(|input| input.as_str().is_some_and(|id| notes.contains_key(id)));
        let gone = if payable {
            0
        } else {
            one["gone"].as_u64().unwrap_or(0) + 1
        };
        one["gone"] = json!(gone);
        let missing = (!payable).then(|| one["missing"].as_u64().unwrap_or(tip));
        one["missing"] = json!(missing);
        self.paid.insert(item.to_owned(), one);
        if gone >= u64::from(GONE) && missing.is_some_and(|since| last_final > since) {
            if self.landed(item, op, last_final)? {
                let one = self.paid.get_mut(item)?;
                one["final"] = json!(true);
                one["tx"] = Value::Null;
                return Some(Event::Final {
                    item: item.to_owned(),
                });
            }
            self.paid.remove(item);
            return Some(Event::Unsent {
                item: item.to_owned(),
                why: "the money was used for something else first".to_owned(),
            });
        }
        if payable && taken {
            let claim = hex::decode(op["payload"]["inscription"].as_str()?).ok()?;
            return Some(match self.pay(item, &claim) {
                Ok(fee) => Event::Paid {
                    item: item.to_owned(),
                    fee,
                },
                Err(Refused::Never(why)) => {
                    self.paid.remove(item);
                    Event::Unsent {
                        item: item.to_owned(),
                        why,
                    }
                }
                Err(Refused::Syncing(_) | Refused::Later(_)) => return None,
            });
        }
        if payable {
            self.submit(item);
        }
        None
    }

    pub fn step(&mut self) -> Vec<Event> {
        let mut events = Vec::new();
        let open: Vec<String> = self
            .paid
            .iter()
            .filter(|(_, one)| one["final"] != true)
            .map(|(item, _)| item.clone())
            .collect();
        if !open.is_empty() {
            let Ok(info) = self.ready() else {
                self.looks.clear();
                return events;
            };
            let (Some(tip), Some(last_final)) = (number(&info["slot"]), number(&info["lib_slot"]))
            else {
                return events;
            };
            let before = json!(self.paid);
            for item in open {
                events.extend(self.follow(&item, tip, last_final));
            }
            if before != json!(self.paid) {
                if let Err(error) = self.save() {
                    eprintln!("treasure_hunt: cannot save the payments: {error}");
                }
            }
        }
        let waiting = self
            .paid
            .values()
            .any(|one| one["final"] != true && one["seen"].is_null());
        if waiting {
            return events;
        }
        if let Some((item, claim)) = self.queue.pop_front() {
            let (why, counts) = match self.pay(&item, &claim) {
                Ok(fee) => {
                    events.push(Event::Paid { item, fee });
                    self.next();
                    return events;
                }
                Err(Refused::Never(why)) => {
                    events.push(Event::Unsent { item, why });
                    self.next();
                    return events;
                }
                Err(Refused::Syncing(why)) => (why, 0),
                Err(Refused::Later(why)) => (why, 1),
            };
            self.tries += counts;
            if self.tries >= TRIES {
                events.push(Event::Unsent { item, why });
                self.next();
                return events;
            }
            let news = Some((item.clone(), why.clone()));
            if self.said != news {
                self.said = news;
                events.push(Event::Waiting {
                    item: item.clone(),
                    why,
                });
            }
            self.queue.push_front((item, claim));
        }
        events
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::{Arc, Mutex};

    const WALLET: &str = "0300000000000000000000000000000000000000000000000000000000000000";

    #[derive(Default)]
    struct Chain {
        notes: BTreeMap<String, u64>,
        channels: BTreeMap<String, (String, u64)>,
        pool: Vec<Value>,
        funded: u32,
        submitted: u32,
        slot: u64,
        lib: u64,
        fee: u64,
        down: bool,
    }

    impl Chain {
        fn mine(&mut self) {
            self.slot += 1;
            for tx in std::mem::take(&mut self.pool) {
                let transfer = tx["mantle_tx"]["ops"][1]["payload"].clone();
                let input = transfer["inputs"][0].as_str().unwrap().to_owned();
                if self.notes.remove(&input).is_some() {
                    let left = transfer["outputs"][0]["value"].as_u64().unwrap();
                    self.notes.insert(format!("{:064x}", self.slot + 100), left);
                    let op = &tx["mantle_tx"]["ops"][0];
                    let message = hex::encode(message_id(op).unwrap());
                    let channel = op["payload"]["channel_id"].as_str().unwrap().to_owned();
                    self.channels.insert(channel, (message, self.slot));
                }
            }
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
                "wallet_get_balance" => json!(self.notes.values().sum::<u64>().to_string()),
                "wallet_get_notes" => json!({"notes": self.notes.iter()
                    .map(|(id, value)| json!({"id": id, "value": value.to_string()})).collect::<Vec<_>>()}),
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
                    let Some((message, slot)) = self.channels.get(args[0].as_str().unwrap()) else {
                        return Err(format!("No channel found for id ChannelId({})", args[0]));
                    };
                    json!({"tip_message": message, "tip_slot": slot, "accredited_keys": []})
                }
                "get_blocks" if args[0].as_u64() <= Some(self.lib) => json!([{"transactions": []}]),
                _ => return Err(format!("unknown method {method}")),
            })
        }
    }

    fn start(name: &str) -> (Arc<Mutex<Chain>>, PathBuf) {
        let dir =
            std::env::temp_dir().join(format!("glassworks-pay-{}-{name}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let chain = Chain {
            notes: BTreeMap::from([("01".repeat(32), 50_000)]),
            fee: 1700,
            ..Chain::default()
        };
        let path = dir.join("paid.json");
        let _ = std::fs::remove_file(&path);
        (Arc::new(Mutex::new(chain)), path)
    }

    fn payer(chain: &Arc<Mutex<Chain>>, path: &PathBuf) -> Payer {
        let chain = Arc::clone(chain);
        let call = move |method: &str, args: Value| chain.lock().unwrap().answer(method, &args);
        Payer::open(path.clone(), Box::new(call)).unwrap()
    }

    #[test]
    fn a_claim_waits_for_a_starting_node_and_a_lost_reply_and_is_then_paid_once() {
        let (chain, path) = start("waits");
        let faults = Arc::new(Mutex::new(VecDeque::from([
            ("get_cryptarchia_info", "timeout"),
            ("wallet_fund_tx", "timeout"),
            (
                "wallet_fund_tx",
                "Wallet does not have enough funds, available=0",
            ),
            (
                "wallet_fund_tx",
                "Wallet does not have enough funds, available=0",
            ),
            ("wallet_get_balance", "timeout"),
        ])));
        let (inner, left) = (Arc::clone(&chain), Arc::clone(&faults));
        let call = move |method: &str, args: Value| {
            let mut left = left.lock().unwrap();
            if left.front().is_some_and(|(at, _)| *at == method) {
                return Err(left.pop_front().unwrap().1.to_owned());
            }
            inner.lock().unwrap().answer(method, &args)
        };
        let mut payer = Payer::open(path, Box::new(call)).unwrap();
        payer.order("a".into(), b"claim".to_vec());
        let events: Vec<_> = (0..6).flat_map(|_| payer.step()).collect();
        assert!(faults.lock().unwrap().is_empty());
        assert_eq!(
            events
                .iter()
                .filter(|event| matches!(event, Event::Waiting { .. }))
                .count(),
            events.len() - 1
        );
        assert!(matches!(events.last(), Some(Event::Paid { .. })));
        assert_eq!(chain.lock().unwrap().submitted, 1);
    }

    #[test]
    fn a_block_between_reading_the_money_and_paying_only_delays_the_claim() {
        let (chain, path) = start("block");
        let inner = Arc::clone(&chain);
        let first = Mutex::new(true);
        let call = move |method: &str, args: Value| {
            let mut chain = inner.lock().unwrap();
            if method == "wallet_fund_tx" && std::mem::take(&mut *first.lock().unwrap()) {
                chain.notes = BTreeMap::from([("03".repeat(32), 40_000)]);
            }
            chain.answer(method, &args)
        };
        let mut payer = Payer::open(path, Box::new(call)).unwrap();
        payer.order("a".into(), b"claim".to_vec());
        assert!(matches!(&payer.step()[..], [Event::Waiting { .. }]));
        assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
        assert_eq!(chain.lock().unwrap().submitted, 1);
    }

    #[test]
    fn a_claim_that_is_always_refused_comes_back_in_the_end() {
        let (chain, path) = start("always");
        let inner = Arc::clone(&chain);
        let call = move |method: &str, args: Value| {
            if method == "wallet_fund_tx" {
                return Err("no".to_owned());
            }
            inner.lock().unwrap().answer(method, &args)
        };
        let mut payer = Payer::open(path, Box::new(call)).unwrap();
        payer.order("a".into(), b"claim".to_vec());
        let events: Vec<_> = (0..2 * TRIES).flat_map(|_| payer.step()).collect();
        assert!(matches!(
            &events[..],
            [Event::Waiting { .. }, Event::Unsent { .. }]
        ));
        assert!(!payer.waits("a"));
    }

    #[test]
    fn a_claim_is_paid_once_and_reported_when_final() {
        let (chain, path) = start("once");
        let mut payer = payer(&chain, &path);
        assert_eq!(payer.quote().unwrap()["balance"], 50_000);
        assert_eq!(chain.lock().unwrap().funded, 0);
        payer.order("a".into(), b"claim".to_vec());
        payer.order("a".into(), b"claim".to_vec());
        assert_eq!(
            payer.step(),
            [Event::Paid {
                item: "a".into(),
                fee: 1700
            }]
        );
        assert_eq!(payer.step(), []);
        chain.lock().unwrap().mine();
        assert_eq!(payer.step(), []);
        chain.lock().unwrap().lib = 1;
        assert_eq!(payer.step(), [Event::Final { item: "a".into() }]);
        payer.order("a".into(), b"claim".to_vec());
        assert_eq!(payer.step(), []);
        assert_eq!(chain.lock().unwrap().funded, 1);
        assert_eq!(payer.quote().unwrap()["balance"], 48_300);
    }

    #[test]
    fn a_restart_sends_the_same_transaction_again_instead_of_paying_twice() {
        let (chain, path) = start("restart");
        let mut first = payer(&chain, &path);
        first.order("a".into(), b"claim".to_vec());
        first.step();
        chain.lock().unwrap().pool.clear();
        let mut second = payer(&chain, &path);
        assert!(second.knows("a"));
        second.step();
        chain.lock().unwrap().mine();
        chain.lock().unwrap().lib = 1;
        assert_eq!(second.step(), [Event::Final { item: "a".into() }]);
        assert_eq!(chain.lock().unwrap().funded, 1);
        assert_eq!(chain.lock().unwrap().channels.len(), 1);
    }

    fn take(chain: &Arc<Mutex<Chain>>) -> String {
        let mut chain = chain.lock().unwrap();
        let channel = chain.pool[0]["mantle_tx"]["ops"][0]["payload"]["channel_id"]
            .as_str()
            .unwrap()
            .to_owned();
        chain.pool.clear();
        chain.slot += 1;
        let slot = chain.slot;
        chain
            .channels
            .insert(channel.clone(), ("66".repeat(32), slot));
        channel
    }

    #[test]
    fn a_taken_channel_is_paid_again_only_when_that_is_final() {
        let (chain, path) = start("taken");
        let mut first = payer(&chain, &path);
        first.order("a".into(), b"claim".to_vec());
        first.step();
        let stolen = take(&chain);
        for _ in 0..2 * GONE {
            assert_eq!(first.step(), []);
        }
        assert_eq!(chain.lock().unwrap().funded, 1);
        chain.lock().unwrap().lib = 1;
        let mut second = payer(&chain, &path);
        assert_eq!(
            second.step(),
            [Event::Paid {
                item: "a".into(),
                fee: 1700
            }]
        );
        assert_eq!(second.step(), []);
        chain.lock().unwrap().mine();
        chain.lock().unwrap().lib = 2;
        assert_eq!(second.step(), [Event::Final { item: "a".into() }]);
        let chain = chain.lock().unwrap();
        assert_eq!((chain.funded, chain.channels.len()), (2, 2));
        assert_eq!(chain.channels[&stolen].0, "66".repeat(32));
        assert_eq!(chain.notes.values().sum::<u64>(), 48_300);
    }

    #[test]
    fn a_channel_that_is_given_back_by_a_fork_takes_the_first_transaction() {
        let (chain, path) = start("back");
        let mut payer = payer(&chain, &path);
        payer.order("a".into(), b"claim".to_vec());
        payer.step();
        take(&chain);
        assert_eq!(payer.step(), []);
        chain.lock().unwrap().channels.clear();
        assert_eq!(payer.step(), []);
        chain.lock().unwrap().mine();
        let slot = chain.lock().unwrap().slot;
        chain.lock().unwrap().lib = slot;
        assert_eq!(payer.step(), [Event::Final { item: "a".into() }]);
        assert_eq!(chain.lock().unwrap().funded, 1);
    }

    #[test]
    fn a_new_payment_that_fails_hands_the_claim_back() {
        let (chain, path) = start("broke");
        let mut payer = payer(&chain, &path);
        payer.order("a".into(), b"claim".to_vec());
        payer.step();
        take(&chain);
        chain.lock().unwrap().lib = 1;
        chain.lock().unwrap().fee = MAX_FEE + 1;
        assert!(matches!(&payer.step()[..], [Event::Unsent { .. }]));
        assert!(!payer.knows("a"));
        assert!(
            !super::Payer::open(path, Box::new(|_, _| Err(String::new())))
                .unwrap()
                .knows("a")
        );
    }

    #[test]
    fn claims_wait_for_each_other_because_the_change_is_needed() {
        let (chain, path) = start("queue");
        let mut payer = payer(&chain, &path);
        payer.order("a".into(), b"one".to_vec());
        payer.order("b".into(), b"two".to_vec());
        payer.step();
        payer.step();
        assert_eq!(chain.lock().unwrap().funded, 1);
        chain.lock().unwrap().mine();
        assert_eq!(
            payer.step(),
            [Event::Paid {
                item: "b".into(),
                fee: 1700
            }]
        );
        chain.lock().unwrap().mine();
        assert_eq!(chain.lock().unwrap().channels.len(), 2);
    }

    #[test]
    fn nothing_is_sent_without_a_node_money_or_a_fair_fee() {
        let (chain, path) = start("refused");
        let mut payer = payer(&chain, &path);
        for spoil in [
            |c: &mut Chain| c.down = true,
            |c: &mut Chain| c.fee = MAX_FEE + 1,
            |c: &mut Chain| c.notes.clear(),
        ] {
            spoil(&mut chain.lock().unwrap());
            payer.order("a".into(), b"claim".to_vec());
            assert!(matches!(&payer.step()[..], [Event::Unsent { .. }]));
            assert!(!payer.knows("a"));
            chain.lock().unwrap().down = false;
        }
        assert_eq!(chain.lock().unwrap().submitted, 0);
    }

    #[test]
    fn a_claim_whose_money_is_gone_can_be_sent_anew() {
        let (chain, path) = start("gone");
        let mut payer = payer(&chain, &path);
        payer.order("a".into(), b"claim".to_vec());
        payer.step();
        {
            let mut chain = chain.lock().unwrap();
            chain.pool.clear();
            chain.notes = BTreeMap::from([("02".repeat(32), 9_000)]);
        }
        let mut events: Vec<_> = (0..2 * GONE).flat_map(|_| payer.step()).collect();
        assert_eq!(events, []);
        {
            let mut chain = chain.lock().unwrap();
            chain.slot = 1;
            chain.lib = 1;
        }
        events.extend(payer.step());
        assert!(matches!(&events[..], [Event::Unsent { .. }]));
        payer.order("a".into(), b"claim".to_vec());
        assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    }
}
