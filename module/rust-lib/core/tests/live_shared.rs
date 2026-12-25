use ed25519_dalek::{Signer, SigningKey};
use glassworks_net::pay::{Event, Payer};
use glassworks_net::post::tx_hash;
use serde_json::{json, Value};
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const ROOT: &str = "0000000000000000000000000000000000000000000000000000000000000000";

fn node(method: &str, args: &Value) -> Result<Value, String> {
    let script = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../tools/chain.sh");
    let words = args
        .as_array()
        .unwrap()
        .iter()
        .map(|a| a.as_str().map_or_else(|| a.to_string(), str::to_owned));
    let out = Command::new(script)
        .args(["call", method])
        .args(words)
        .output()
        .map_err(|e| e.to_string())?;
    let text = String::from_utf8_lossy(&out.stdout).into_owned();
    let line = text.lines().rev().find(|line| line.starts_with('{'));
    let reply: Value = serde_json::from_str(line.ok_or("no reply")?).map_err(|e| e.to_string())?;
    let result = &reply["result"];
    if result["success"] == true {
        Ok(result["value"].clone())
    } else {
        Err(result["error"].as_str().unwrap_or("refused").to_owned())
    }
}

fn parsed(value: Value) -> Value {
    value
        .as_str()
        .and_then(|text| serde_json::from_str(text).ok())
        .unwrap_or(value)
}

fn rival() -> SigningKey {
    SigningKey::from_bytes(&[99; 32])
}

fn rival_key() -> String {
    hex::encode(rival().verifying_key().to_bytes())
}

fn state(channel: &Value) -> Option<Value> {
    node("get_channel_state", &json!([channel]))
        .ok()
        .map(parsed)
}

fn wallet_other_than(rich: &str) -> String {
    parsed(node("wallet_get_known_addresses", &json!([])).unwrap())
        .as_array()
        .unwrap()
        .iter()
        .map(|address| address.as_str().unwrap().to_owned())
        .find(|address| {
            address != rich
                && parsed(node("wallet_get_balance", &json!([address])).unwrap_or(json!("0")))
                    .to_string()
                    .trim_matches('"')
                    .parse::<u64>()
                    .unwrap_or(0)
                    > 10_000_000_000
        })
        .expect("the rival needs a wallet of its own")
}

fn fund(op: &Value, wallet: &str) -> Result<Value, String> {
    let request = json!({
        "tip": null,
        "tx_builder": {"mantle_tx": {"ops": [op]}, "ledger_inputs": [],
            "pending_transfer": {"inputs": [], "outputs": []}, "channel_multi_sig_proofs": {}},
        "change_public_key": wallet, "funding_public_keys": [wallet],
        "max_tx_fee": 1_000_000, "priority_fee_percent": 12,
    });
    node("wallet_fund_tx", &json!([request.to_string()])).map(parsed)
}

fn configure(channel: &Value, ours: &Value, frame: u32, wallet: &str) {
    let op = json!({"opcode": 16, "payload": {
        "channel": channel, "parent": ROOT, "keys": [rival_key(), ours],
        "posting_timeframe": frame, "posting_timeout": 0,
        "configuration_threshold": 1, "transfer_threshold": 1,
    }});
    println!("rival pays with {wallet}");
    let mut tries = 0;
    let funded = loop {
        match fund(&op, wallet) {
            Ok(funded) => break funded,
            Err(why) if tries < 20 => println!("try {tries}: {why}"),
            Err(why) => panic!("{why}"),
        }
        tries += 1;
        std::thread::sleep(Duration::from_secs(3));
    };
    let signed = json!({"mantle_tx": funded["funded_tx"],
        "ops_proofs": [{"ChannelMultiSigProof": {"signatures": {}}}, funded["transfer_proof"]]});
    node("submit_signed_transaction", &json!([signed.to_string()])).expect("the node takes it");
    let end = Instant::now() + Duration::from_secs(120);
    while state(channel).is_none() {
        assert!(Instant::now() < end, "the rival never got the channel");
        std::thread::sleep(Duration::from_secs(1));
    }
    println!("rival's channel: {}", state(channel).unwrap());
}

fn post_on_top(channel: &Value, wallet: &str) {
    let end = Instant::now() + Duration::from_secs(150);
    let mine = loop {
        assert!(
            Instant::now() < end,
            "our claim never landed in the shared channel"
        );
        let tip = state(channel).unwrap()["tip_message"].clone();
        if tip != ROOT {
            break tip;
        }
        std::thread::sleep(Duration::from_secs(1));
    };
    println!("our claim landed in the shared channel, tip {mine}");
    while state(channel).unwrap()["tip_message"] == mine {
        assert!(Instant::now() < end, "the rival could not post on top");
        let op = json!({"opcode": 17, "payload": {
            "channel_id": channel, "inscription": hex::encode("on top"), "parent": mine,
            "signer": rival_key(),
        }});
        if let Ok(funded) = fund(&op, wallet) {
            let tx = &funded["funded_tx"];
            let signature = hex::encode(rival().sign(&tx_hash(tx).unwrap()).to_bytes());
            let signed = json!({"mantle_tx": tx,
                "ops_proofs": [{"Ed25519Sig": signature}, funded["transfer_proof"]]});
            if let Err(why) = node("submit_signed_transaction", &json!([signed.to_string()])) {
                println!("rival refused: {why}");
            }
        }
        for _ in 0..15 {
            std::thread::sleep(Duration::from_secs(1));
            if state(channel).unwrap()["tip_message"] != mine {
                break;
            }
        }
    }
    println!("the rival posted on top");
}

fn play(name: &str, frame: u32, on_top: bool) -> Vec<Event> {
    let sent: Arc<Mutex<Vec<Value>>> = Arc::default();
    let log = Arc::clone(&sent);
    let call = move |method: &str, args: Value| {
        if method == "submit_signed_transaction" {
            let tx: Value = serde_json::from_str(args[0].as_str().unwrap()).unwrap();
            let ops = &tx["mantle_tx"]["ops"];
            let channel = ops[0]["payload"]["channel_id"].clone();
            let first = log.lock().unwrap().is_empty();
            log.lock().unwrap().push(channel.clone());
            if first {
                let wallet =
                    wallet_other_than(ops[1]["payload"]["outputs"][0]["pk"].as_str().unwrap());
                configure(&channel, &ops[0]["payload"]["signer"], frame, &wallet);
                let reply = node(method, &args);
                println!("our claim sent: {reply:?}");
                if on_top {
                    post_on_top(&channel, &wallet);
                }
                return reply;
            }
        }
        node(method, &args)
    };
    let path = std::env::temp_dir().join(format!("glassworks-{name}-{}.json", std::process::id()));
    let mut payer = Payer::open(path.clone(), Box::new(call)).unwrap();
    payer.order("item".into(), format!("claim {name}").into_bytes());
    let mut events = Vec::new();
    let start = Instant::now();
    while !matches!(
        events.last(),
        Some(Event::Final { .. } | Event::Unsent { .. })
    ) {
        if start.elapsed() > Duration::from_secs(240) {
            println!("gave up waiting after 240 s");
            break;
        }
        for event in payer.step() {
            println!("{:>4} s  {event:?}", start.elapsed().as_secs());
            events.push(event);
        }
        std::thread::sleep(Duration::from_secs(3));
    }
    let sent = sent.lock().unwrap();
    println!(
        "{name}: sent {} times, first channel now {}",
        sent.len(),
        state(&sent[0]).unwrap()
    );
    let _ = std::fs::remove_file(path);
    events
}

#[test]
#[ignore = "needs a local chain: tools/chain.sh start"]
fn a_claim_refused_in_a_channel_shared_with_a_rival_is_paid_again() {
    let events = play("fixed", 0, false);
    assert!(
        matches!(events.last(), Some(Event::Final { .. })),
        "{events:?}"
    );
}

#[test]
#[ignore = "needs a local chain: tools/chain.sh start"]
fn a_claim_that_landed_in_a_shared_channel_is_not_called_unsent() {
    let events = play("rotating", 1, true);
    assert!(
        matches!(events.last(), Some(Event::Final { .. })),
        "{events:?}"
    );
}
