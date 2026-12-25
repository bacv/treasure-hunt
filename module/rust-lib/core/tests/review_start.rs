mod common;
use common::*;
use glassworks_net::pay::{Event, Payer};
use serde_json::{json, Value};

fn events_after_a_long_pause(name: &str, change: fn(&mut Value)) -> (Vec<Event>, u32) {
    let chain = chain();
    let path = folder(name).join("paid.json");
    chain.lock().unwrap().slot = 4_000;
    let mut payer = Payer::open(path.clone(), call(&chain)).unwrap();
    payer.order("a".into(), b"claim".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    drop(payer);
    let mut saved: Value = serde_json::from_slice(&std::fs::read(&path).unwrap()).unwrap();
    change(&mut saved["a"]);
    std::fs::write(&path, saved.to_string()).unwrap();
    {
        let mut chain = chain.lock().unwrap();
        chain.mine();
        let (id, _) = chain.channels.first_key_value().unwrap();
        let id = id.clone();
        chain
            .channels
            .insert(id, ("66".repeat(32), 4_002, "ab".repeat(32)));
        chain.slot = 6_000;
        chain.mine();
        chain.lib = 5_990;
    }
    let mut payer = Payer::open(path, call(&chain)).unwrap();
    let mut events = Vec::new();
    for _ in 0..60 {
        events.extend(payer.step());
        let mut chain = chain.lock().unwrap();
        chain.mine();
        chain.lib = chain.slot - 1;
    }
    let funded = chain.lock().unwrap().funded;
    (events, funded)
}

#[test]
fn a_claim_mined_while_the_game_was_closed_right_after_paying_is_found_again() {
    let (events, funded) = events_after_a_long_pause("closed", |_| {});
    assert!(
        matches!(&events[..], [Event::Final { .. }]) && funded == 1,
        "the claim is in a final block, but the player was told {events:?}"
    );
}

#[test]
fn a_claim_in_a_payments_file_without_a_start_slot_is_found_again() {
    let (events, funded) = events_after_a_long_pause("older-file", |one| {
        one["from"] = json!(null);
    });
    assert!(
        matches!(&events[..], [Event::Final { .. }]) && funded == 1,
        "the claim is in a final block, but the player was told {events:?}"
    );
}
