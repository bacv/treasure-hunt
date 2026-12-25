mod common;
use common::*;
use glassworks_net::pay::{Event, Payer};
use serde_json::{json, Value};
use std::collections::BTreeMap;

#[test]
fn a_claim_that_never_landed_in_a_shared_channel_is_not_final() {
    let chain = chain();
    let node = call(&chain);
    let ours = std::sync::Arc::new(std::sync::Mutex::new(Value::Null));
    let o = ours.clone();
    let shared = Box::new(move |m: &str, a: Value| {
        let mut r = node(m, a)?;
        if m == "get_channel_state" {
            r["accredited_keys"]
                .as_array_mut()
                .unwrap()
                .push(o.lock().unwrap().clone());
        }
        Ok(r)
    });
    let mut p = Payer::open(folder("never-landed").join("paid.json"), shared).unwrap();
    p.order("a".into(), b"claim".to_vec());
    p.step();
    {
        let mut c = chain.lock().unwrap();
        *ours.lock().unwrap() = json!(signer_of(&c.pool[0]));
        let id = channel_of(&c.pool[0]);
        c.pool.clear();
        c.channels.insert(id, ("66".repeat(32), 1, "ab".repeat(32)));
        c.notes = BTreeMap::from([("02".repeat(32), 30_000)]);
        c.slot = 5;
        c.lib = 1;
    }
    let mut e: Vec<_> = (0..12).flat_map(|_| p.step()).collect();
    {
        let mut c = chain.lock().unwrap();
        c.slot = 50;
        c.lib = 40;
    }
    e.extend(p.step());
    assert!(!e.iter().any(|e| matches!(e, Event::Final { .. })), "{e:?}");
}
