mod common;
use common::*;
use glassworks_net::pay::{Call, Event, Payer};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::sync::{Arc, Mutex};

type States = Arc<Mutex<BTreeMap<String, Value>>>;

fn call_with(chain: &Arc<Mutex<Chain>>, states: &States) -> Call {
    let inner = call(chain);
    let states = Arc::clone(states);
    Box::new(move |method: &str, args: Value| {
        if method == "get_channel_state" {
            let id = args[0].as_str().unwrap_or_default().to_owned();
            if let Some(state) = states.lock().unwrap().get(&id) {
                return Ok(state.clone());
            }
        }
        inner(method, args)
    })
}

fn told(events: &[Event], wanted: &str) -> bool {
    events.iter().any(|event| match event {
        Event::Paid { item, .. } | Event::Final { item } | Event::Unsent { item, .. } => {
            item == wanted
        }
        Event::Waiting { .. } => false,
    })
}

#[test]
fn a_channel_made_with_another_key_in_front_of_ours_does_not_hold_every_claim_for_good() {
    let chain = chain();
    let states: States = Arc::default();
    let path = folder("second-key").join("paid.json");
    let mut payer = Payer::open(path.clone(), call_with(&chain, &states)).unwrap();
    payer.order("a".into(), b"claim a".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    {
        let mut chain = chain.lock().unwrap();
        let seen_in_mempool = chain.pool[0].clone();
        let squatter = "66".repeat(32);
        let slot = chain.slot + 1;
        let id = channel_of(&seen_in_mempool);
        chain
            .channels
            .insert(id.clone(), (squatter.clone(), slot, "00".repeat(32)));
        states.lock().unwrap().insert(
            id,
            json!({"accredited_keys": [squatter, signer_of(&seen_in_mempool)], "tip_slot": slot,
                "tip_message": "00".repeat(32), "configuration_threshold": 1}),
        );
        chain.mine();
        assert_eq!(
            chain.balance(),
            50_000,
            "the victim's transaction is refused: only the first key may inscribe"
        );
    }
    payer.order("b".into(), b"claim b".to_vec());
    let mut events = Vec::new();
    for _ in 0..300 {
        events.extend(payer.step());
        let mut chain = chain.lock().unwrap();
        chain.mine();
        chain.lib = chain.slot;
    }
    let chain = chain.lock().unwrap();
    assert!(
        told(&events, "a") && told(&events, "b"),
        "after 300 final blocks claim a is neither final, paid again nor handed back, and claim b was never paid: \
         events {events:?}, payments made {}, times the dead transaction was sent {}",
        chain.funded,
        chain.submitted
    );
}

#[test]
fn a_restart_frees_the_claims_held_behind_such_a_channel() {
    let chain = chain();
    let states: States = Arc::default();
    let path = folder("second-key-restart").join("paid.json");
    let mut payer = Payer::open(path.clone(), call_with(&chain, &states)).unwrap();
    payer.order("a".into(), b"claim a".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    {
        let mut chain = chain.lock().unwrap();
        let seen_in_mempool = chain.pool[0].clone();
        let squatter = "66".repeat(32);
        let slot = chain.slot + 1;
        let id = channel_of(&seen_in_mempool);
        chain
            .channels
            .insert(id.clone(), (squatter.clone(), slot, "00".repeat(32)));
        states.lock().unwrap().insert(
            id,
            json!({"accredited_keys": [squatter, signer_of(&seen_in_mempool)], "tip_slot": slot,
                "tip_message": "00".repeat(32), "configuration_threshold": 1}),
        );
        chain.mine();
        chain.lib = chain.slot;
    }
    drop(payer);
    let mut again = Payer::open(path, call_with(&chain, &states)).unwrap();
    again.order("b".into(), b"claim b".to_vec());
    let mut events = Vec::new();
    for _ in 0..50 {
        events.extend(again.step());
        let mut chain = chain.lock().unwrap();
        chain.mine();
        chain.lib = chain.slot;
    }
    assert!(
        told(&events, "b"),
        "after a restart the next claim still waits behind the dead one: {events:?}"
    );
}

#[test]
fn a_taken_channel_whose_owner_keeps_changing_its_keys_does_not_hold_the_claim_for_good() {
    let chain = chain();
    let path = folder("reconfigured").join("paid.json");
    let mut payer = payer(&chain, &path);
    payer.order("a".into(), b"claim a".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    let id = {
        let mut chain = chain.lock().unwrap();
        let id = channel_of(&chain.pool[0]);
        let slot = chain.slot + 1;
        chain
            .channels
            .insert(id.clone(), ("66".repeat(32), slot, "ab".repeat(32)));
        chain.mine();
        id
    };
    let mut events = Vec::new();
    for round in 0..600u64 {
        events.extend(payer.step());
        let mut chain = chain.lock().unwrap();
        chain.mine();
        chain.lib = chain.slot.saturating_sub(30);
        if round % 20 == 0 {
            let slot = chain.slot;
            chain.channels.get_mut(&id).unwrap().1 = slot;
        }
    }
    let chain = chain.lock().unwrap();
    assert!(
        chain.funded == 2 || told(&events, "a"),
        "the inscription that took the channel has been final for 570 blocks, its owner changed the keys every 20 \
         blocks (final after 30), and the claim was never paid again or handed back: events {events:?}, payments {}",
        chain.funded
    );
}
