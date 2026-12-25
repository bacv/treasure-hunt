use ed25519_dalek::{Signer, SigningKey};
use glassworks_net::pay::{Event, Payer};
use glassworks_net::post::tx_hash;
use serde_json::{json, Value};
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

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

fn take_channel(channel: &Value, rich: &str) {
    let rival = SigningKey::from_bytes(&[99; 32]);
    let wallet = parsed(node("wallet_get_known_addresses", &json!([])).unwrap())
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
                    > 100_000
        })
        .expect("the rival needs a wallet of its own");
    let op = json!({"opcode": 17, "payload": {
        "channel_id": channel, "inscription": hex::encode("mine now"), "parent": "00".repeat(32),
        "signer": hex::encode(rival.verifying_key().to_bytes()),
    }});
    let request = json!({
        "tip": null,
        "tx_builder": {"mantle_tx": {"ops": [op]}, "ledger_inputs": [],
            "pending_transfer": {"inputs": [], "outputs": []}, "channel_multi_sig_proofs": {}},
        "change_public_key": wallet, "funding_public_keys": [wallet],
        "max_tx_fee": 1_000_000, "priority_fee_percent": 12,
    });
    let funded = parsed(node("wallet_fund_tx", &json!([request.to_string()])).unwrap());
    let tx = &funded["funded_tx"];
    let signature = hex::encode(rival.sign(&tx_hash(tx).unwrap()).to_bytes());
    let signed = json!({"mantle_tx": tx,
        "ops_proofs": [{"Ed25519Sig": signature}, funded["transfer_proof"]]});
    node("submit_signed_transaction", &json!([signed.to_string()])).unwrap();
    let end = Instant::now() + Duration::from_secs(120);
    while node("get_channel_state", &json!([channel])).is_err() {
        assert!(Instant::now() < end, "the rival never got the channel");
        std::thread::sleep(Duration::from_secs(1));
    }
}

#[test]
#[ignore = "needs a local chain: tools/chain.sh start"]
fn a_claim_whose_channel_a_rival_takes_is_paid_again_and_becomes_final() {
    let sent: Arc<Mutex<Vec<Value>>> = Arc::default();
    let log = Arc::clone(&sent);
    let call = move |method: &str, args: Value| {
        if method == "submit_signed_transaction" {
            let tx: Value = serde_json::from_str(args[0].as_str().unwrap()).unwrap();
            let ops = &tx["mantle_tx"]["ops"];
            let channel = ops[0]["payload"]["channel_id"].clone();
            let first = log.lock().unwrap().is_empty();
            if first {
                let rich = ops[1]["payload"]["outputs"][0]["pk"].as_str().unwrap();
                take_channel(&channel, rich);
                println!("the rival has the channel");
            }
            log.lock().unwrap().push(channel);
        }
        node(method, &args)
    };
    let path = std::env::temp_dir().join(format!("glassworks-live-{}.json", std::process::id()));
    let mut payer = Payer::open(path.clone(), Box::new(call)).unwrap();
    payer.order("item".into(), b"a claim".to_vec());
    let mut events = Vec::new();
    let start = Instant::now();
    while !matches!(events.last(), Some(Event::Final { .. })) {
        assert!(start.elapsed() < Duration::from_secs(400), "{events:?}");
        for event in payer.step() {
            println!("{:>4} s  {event:?}", start.elapsed().as_secs());
            events.push(event);
        }
        std::thread::sleep(Duration::from_secs(3));
    }
    assert!(
        matches!(
            &events[..],
            [Event::Paid { .. }, Event::Paid { .. }, Event::Final { .. }]
        ),
        "{events:?}"
    );
    let sent = sent.lock().unwrap();
    let (stolen, last) = (sent.first().unwrap(), sent.last().unwrap());
    assert_ne!(stolen, last);
    let state = |channel: &Value| parsed(node("get_channel_state", &json!([channel])).unwrap());
    let rival = hex::encode(SigningKey::from_bytes(&[99; 32]).verifying_key().to_bytes());
    assert_eq!(state(stolen)["accredited_keys"][0], rival.as_str());
    assert_ne!(state(last)["accredited_keys"][0], rival.as_str());
    let _ = std::fs::remove_file(path);
}
