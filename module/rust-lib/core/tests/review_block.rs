mod common;
use common::*;
use glassworks_net::pay::{Call, Event, Payer};
use serde_json::Value;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

const NEWER: &str = "0000000000000000000000000000000000000000000000000000000000000002";

fn block_before_funding(chain: &Arc<Mutex<Chain>>, armed: &Arc<AtomicBool>) -> Call {
    let node = call(chain);
    let (chain, armed) = (Arc::clone(chain), Arc::clone(armed));
    Box::new(move |method: &str, args: Value| {
        if method == "wallet_fund_tx" && armed.swap(false, Ordering::SeqCst) {
            let mut chain = chain.lock().unwrap();
            chain.slot += 1;
            chain.notes.insert(NEWER.to_owned(), 50_000);
        }
        node(method, args)
    })
}

#[test]
fn a_block_that_changes_the_money_during_a_payment_does_not_hand_the_claim_back() {
    let chain = chain();
    let path = folder("block-first").join("paid.json");
    let armed = Arc::new(AtomicBool::new(true));
    let mut payer = Payer::open(path, block_before_funding(&chain, &armed)).unwrap();
    payer.order("a".into(), b"claim".to_vec());
    let events: Vec<_> = (0..3).flat_map(|_| payer.step()).collect();
    assert!(matches!(&events[..], [Event::Waiting { .. }, Event::Paid { .. }]), "{events:?}");
}

#[test]
fn a_block_during_the_second_payment_of_a_taken_claim_does_not_hand_it_back() {
    let chain = chain();
    let path = folder("block-again").join("paid.json");
    let armed = Arc::new(AtomicBool::new(false));
    let mut payer = Payer::open(path, block_before_funding(&chain, &armed)).unwrap();
    payer.order("a".into(), b"claim".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    {
        let mut chain = chain.lock().unwrap();
        let channel = channel_of(&chain.pool[0]);
        chain.pool.clear();
        chain.slot = 1;
        chain.lib = 1;
        chain.channels.insert(channel, ("66".repeat(32), 1, "ab".repeat(32)));
    }
    armed.store(true, Ordering::SeqCst);
    let events: Vec<_> = (0..3).flat_map(|_| payer.step()).collect();
    assert!(matches!(&events[..], [Event::Paid { .. }]), "{events:?}");
}
