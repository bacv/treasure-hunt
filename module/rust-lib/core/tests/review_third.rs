mod common;
use common::*;
use glassworks_net::pay::{Call, Event, Payer};
use serde_json::{json, Value};
use std::sync::{Arc, Mutex};

type Change = Arc<Mutex<Box<dyn Fn(&mut Value) + Send>>>;

fn call_changed(chain: &Arc<Mutex<Chain>>, change: &Change) -> Call {
    let inner = call(chain);
    let change = Arc::clone(change);
    Box::new(move |method: &str, args: Value| {
        let mut answer = inner(method, args)?;
        if method == "get_channel_state" {
            (change.lock().unwrap())(&mut answer);
        }
        Ok(answer)
    })
}

fn final_with_keys_as(name: &str, keys: Option<Value>) -> (bool, u32) {
    let chain = chain();
    let path = folder(name).join("paid.json");
    let change: Change = Arc::new(Mutex::new(Box::new(move |state: &mut Value| match &keys {
        Some(keys) => state["accredited_keys"] = keys.clone(),
        None => {
            state.as_object_mut().unwrap().remove("accredited_keys");
        }
    })));
    let mut payer = Payer::open(path, call_changed(&chain, &change)).unwrap();
    payer.order("a".into(), b"claim a".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    payer.order("b".into(), b"claim b".to_vec());
    let mut events = Vec::new();
    for _ in 0..40 {
        {
            let mut chain = chain.lock().unwrap();
            chain.mine();
            chain.lib = chain.slot;
        }
        events.extend(payer.step());
    }
    let done = events.iter().any(|event| matches!(event, Event::Final { item } if item == "a"));
    let funded = chain.lock().unwrap().funded;
    (done, funded)
}

#[test]
fn a_claim_that_is_the_last_message_of_its_channel_becomes_final_whatever_form_the_keys_have() {
    assert_eq!(final_with_keys_as("keys-array", Some(json!(["66".repeat(32)]))), (true, 2), "control");
    for (name, keys) in [
        ("keys-absent", None),
        ("keys-null", Some(Value::Null)),
        ("keys-text", Some(json!("66".repeat(32)))),
    ] {
        assert_eq!(
            final_with_keys_as(name, keys.clone()),
            (true, 2),
            "the claim is the channel's last message and its block is final, yet with accredited_keys as {keys:?} \
             it is never final (first value) and the claim behind it is never paid (payments made, second value)"
        );
    }
}

#[test]
#[ignore = "open: a second key that inscribes after our claim makes the game call it not sent"]
fn a_claim_on_the_chain_is_not_handed_back_when_a_second_key_inscribes_after_it() {
    let chain = chain();
    let path = folder("inscribed-over").join("paid.json");
    let over: Arc<Mutex<Option<u64>>> = Arc::default();
    let seen = Arc::clone(&over);
    let change: Change = Arc::new(Mutex::new(Box::new(move |state: &mut Value| {
        let rival = json!("66".repeat(32));
        match *seen.lock().unwrap() {
            None => state["accredited_keys"].as_array_mut().unwrap().push(rival),
            Some(slot) => {
                state["accredited_keys"] = json!([rival]);
                state["tip_message"] = json!("ab".repeat(32));
                state["tip_slot"] = json!(slot);
            }
        }
    })));
    let mut payer = Payer::open(path, call_changed(&chain, &change)).unwrap();
    payer.order("a".into(), b"claim a".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    chain.lock().unwrap().mine();
    assert_eq!(chain.lock().unwrap().channels.len(), 1, "the claim is mined at slot 1");
    assert_eq!(payer.step(), [], "seen on the chain, not final yet");
    chain.lock().unwrap().mine();
    *over.lock().unwrap() = Some(2);
    let mut events = Vec::new();
    for _ in 0..60 {
        {
            let mut chain = chain.lock().unwrap();
            chain.mine();
            chain.lib = chain.slot - 1;
        }
        events.extend(payer.step());
    }
    let handed_back = events.iter().any(|event| matches!(event, Event::Unsent { .. }));
    payer.order("a".into(), b"claim a".to_vec());
    for _ in 0..4 {
        payer.step();
        chain.lock().unwrap().mine();
    }
    let chain = chain.lock().unwrap();
    assert!(
        !handed_back && chain.funded == 1,
        "the claim was mined at slot 1 and that block is final; a second key of the channel inscribed after it at \
         slot 2, and the player was told the claim was not sent: {events:?}. Claiming again then paid a second \
         fee: payments {}, channels with the claim {}, money left {}",
        chain.funded,
        chain.channels.len(),
        chain.balance()
    );
}
