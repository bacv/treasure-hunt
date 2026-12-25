use glassworks_net::pay::{Event, Payer};
use serde_json::Value;
use std::process::Command;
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

#[test]
#[ignore = "needs a local chain: tools/chain.sh start"]
fn a_claim_is_paid_without_asking_again_when_one_reply_of_the_node_is_lost() {
    let first = std::sync::Mutex::new(true);
    let call = move |method: &str, args: Value| {
        let reply = node(method, &args);
        if method == "wallet_fund_tx" && std::mem::take(&mut *first.lock().unwrap()) {
            return Err("the blockchain module does not answer: timeout".to_owned());
        }
        reply
    };
    let path = std::env::temp_dir().join(format!("glassworks-lost-{}.json", std::process::id()));
    let mut payer = Payer::open(path.clone(), Box::new(call)).unwrap();
    payer.order("item".into(), b"a claim".to_vec());
    let mut events = Vec::new();
    let start = Instant::now();
    while start.elapsed() < Duration::from_secs(180)
        && !matches!(events.last(), Some(Event::Final { .. }))
    {
        for event in payer.step() {
            println!("{:>4} s  {event:?}", start.elapsed().as_secs());
            if !matches!(event, Event::Waiting { .. }) {
                events.push(event);
            }
        }
        std::thread::sleep(Duration::from_secs(1));
    }
    let _ = std::fs::remove_file(path);
    assert!(
        matches!(&events[..], [Event::Paid { .. }, Event::Final { .. }]),
        "{events:?}"
    );
}
