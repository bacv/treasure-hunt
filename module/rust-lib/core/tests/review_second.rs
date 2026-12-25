mod common;
use common::*;
use glassworks_net::pay::Event;
use std::collections::BTreeMap;

fn fork_without_the_claim(chain: &std::sync::Arc<std::sync::Mutex<Chain>>, slot: u64, lib: u64) {
    let mut chain = chain.lock().unwrap();
    chain.channels.clear();
    chain.notes = BTreeMap::from([(NOTE.to_owned(), 50_000)]);
    chain.pool.clear();
    chain.slot = slot;
    chain.lib = lib;
    chain.wallet_lags = true;
}

fn forgotten_after(first_miss_before_it_was_mined: bool) -> Option<usize> {
    let chain = chain();
    let path = folder(if first_miss_before_it_was_mined { "stale" } else { "fresh" }).join("paid.json");
    let mut payer = payer(&chain, &path);
    payer.order("a".into(), b"claim".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    let sent = chain.lock().unwrap().pool[0].clone();
    chain.lock().unwrap().slot = 100;
    if first_miss_before_it_was_mined {
        chain.lock().unwrap().wallet_lags = true;
        assert_eq!(payer.step(), []);
    }
    {
        let mut chain = chain.lock().unwrap();
        chain.wallet_lags = false;
        chain.pool = vec![sent.clone()];
        chain.mine();
        assert_eq!(chain.channels.len(), 1);
    }
    assert_eq!(payer.step(), [], "the claim is on the chain at slot 101 and not final");
    fork_without_the_claim(&chain, 125, 120);
    let mut steps = 0;
    let mut events = Vec::new();
    while steps < 12 && events.is_empty() {
        events = payer.step();
        steps += 1;
    }
    let forgotten = events.iter().any(|event| matches!(event, Event::Unsent { .. }));
    if !forgotten {
        return None;
    }
    {
        let mut chain = chain.lock().unwrap();
        chain.wallet_lags = false;
        chain.pool = vec![sent];
        chain.notes.insert("00".repeat(32), 20_000);
    }
    payer.order("a".into(), b"claim".to_vec());
    for _ in 0..4 {
        payer.step();
        chain.lock().unwrap().mine();
    }
    let chain = chain.lock().unwrap();
    assert_eq!((chain.funded, chain.channels.len()), (2, 2), "the stand-in mined both");
    assert_eq!(chain.balance(), 70_000 - 2 * 1700);
    Some(steps)
}

#[test]
fn a_miss_from_before_the_claim_was_seen_on_the_chain_does_not_count_after_a_fork() {
    assert_eq!(
        forgotten_after(false),
        None,
        "control: money first missing at slot 125 with slot 120 final is not yet a reason to forget"
    );
    assert_eq!(
        forgotten_after(true),
        None,
        "the claim was seen on the chain in between, so the miss at slot 100 is over; yet after the fork it was \
         handed back after this many steps with only slot 120 final and the first new miss at slot 125, \
         and claiming again paid a second fee while the first transaction was mined too"
    );
}

#[test]
fn a_miss_from_before_the_channel_was_taken_does_not_count_after_a_fork() {
    let chain = chain();
    let path = folder("miss-before-take").join("paid.json");
    let mut payer = payer(&chain, &path);
    payer.order("a".into(), b"claim".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    let channel = channel_of(&chain.lock().unwrap().pool[0]);
    chain.lock().unwrap().slot = 100;
    chain.lock().unwrap().wallet_lags = true;
    for _ in 0..11 {
        assert_eq!(payer.step(), []);
    }
    chain
        .lock()
        .unwrap()
        .channels
        .insert(channel, ("66".repeat(32), 101, "ab".repeat(32)));
    chain.lock().unwrap().slot = 101;
    assert_eq!(payer.step(), []);
    fork_without_the_claim(&chain, 125, 120);
    for _ in 0..20 {
        assert_eq!(payer.step(), []);
    }
    assert!(payer.knows("a"));
}

#[test]
fn a_claim_that_was_handed_back_is_not_paid_by_itself_after_a_restart() {
    use glassworks_net::pay::Payer;
    let chain = chain();
    let path = folder("stale-queue").join("paid.json");
    let node = call(&chain);
    let watched = std::sync::Arc::clone(&chain);
    let closing = Box::new(move |method: &str, args: serde_json::Value| {
        let second = watched.lock().unwrap().submitted == 1;
        if method == "submit_signed_transaction" && second {
            panic!("the game is closed while the node takes the second claim");
        }
        node(method, args)
    });
    let mut first = Payer::open(path.clone(), closing).unwrap();
    first.order("a".into(), b"one".to_vec());
    first.order("b".into(), b"two".to_vec());
    assert!(matches!(&first.step()[..], [Event::Paid { .. }]));
    chain.lock().unwrap().mine();
    let closed = std::panic::catch_unwind(std::panic::AssertUnwindSafe(move || first.step()));
    assert!(closed.is_err(), "the game was closed during the second payment");

    let mut second = payer(&chain, &path);
    assert!(second.knows("b") && !second.waits("b"));
    {
        let mut chain = chain.lock().unwrap();
        chain.pool.clear();
        chain.notes = BTreeMap::from([("02".repeat(32), 30_000)]);
        chain.lib = 1;
    }
    let mut events: Vec<_> = (0..12).flat_map(|_| second.step()).collect();
    {
        let mut chain = chain.lock().unwrap();
        chain.slot = 5;
        chain.lib = 5;
    }
    events.extend(second.step());
    assert!(
        events.iter().any(|event| matches!(event, Event::Unsent { item, .. } if item == "b")),
        "the player is told that b was not sent: {events:?}"
    );
    assert_eq!(chain.lock().unwrap().funded, 2);
    drop(second);

    let mut third = payer(&chain, &path);
    let later: Vec<_> = (0..3).flat_map(|_| third.step()).collect();
    assert_eq!(
        (chain.lock().unwrap().funded, later.clone()),
        (2, Vec::new()),
        "b was handed back and the player did not claim it again, yet after a restart it was paid from the \
         waiting list that still held it on disk"
    );
}

#[test]
fn a_claim_on_the_chain_becomes_final_even_when_a_second_key_keeps_reconfiguring_its_channel() {
    let chain = chain();
    let path = folder("reconfigured-ours").join("paid.json");
    let node = call(&chain);
    let two_keys = Box::new(move |method: &str, args: serde_json::Value| {
        let mut answer = node(method, args)?;
        if method == "get_channel_state" {
            let keys = answer["accredited_keys"].as_array_mut().unwrap();
            keys.push("66".repeat(32).into());
        }
        Ok(answer)
    });
    let mut payer = glassworks_net::pay::Payer::open(path, two_keys).unwrap();
    payer.order("a".into(), b"claim".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    let channel = channel_of(&chain.lock().unwrap().pool[0]);
    chain.lock().unwrap().mine();
    let claimed_at = chain.lock().unwrap().channels[&channel].1;
    let mut events = Vec::new();
    for _ in 0..60 {
        {
            let mut chain = chain.lock().unwrap();
            chain.mine();
            chain.lib = chain.slot - 1;
            let slot = chain.slot;
            chain.channels.get_mut(&channel).unwrap().1 = slot;
        }
        events.extend(payer.step());
    }
    let chain = chain.lock().unwrap();
    assert!(
        events.iter().any(|event| matches!(event, Event::Final { .. })),
        "the claim is the last message of its channel since slot {claimed_at} and slot {} is final, but a config \
         operation by a second key moved tip_slot to {} each block, so the claim is never reported final: {events:?}",
        chain.lib,
        chain.slot
    );
}

fn final_with_the_claim_mined_again(name: &str, tip: u64, again: u64, lib: u64, how: &str) -> bool {
    let chain = chain();
    let path = folder(name).join("paid.json");
    let mut one = payer(&chain, &path);
    one.order("a".into(), b"claim".to_vec());
    assert!(matches!(&one.step()[..], [Event::Paid { .. }]));
    let channel = channel_of(&chain.lock().unwrap().pool[0]);
    chain.lock().unwrap().slot = 9;
    chain.lock().unwrap().mine();
    chain.lock().unwrap().slot = 20;
    assert_eq!(one.step(), []);
    let mined = chain.lock().unwrap().channels[&channel].clone();
    match how {
        "free" => {
            chain.lock().unwrap().channels.clear();
            assert_eq!(one.step(), []);
        }
        "taken" => {
            let other = ("66".repeat(32), 15, "ab".repeat(32));
            chain.lock().unwrap().channels.insert(channel.clone(), other);
            assert_eq!(one.step(), []);
        }
        "restart" => one = payer(&chain, &path),
        _ => {}
    }
    {
        let mut chain = chain.lock().unwrap();
        chain.channels.insert(channel, (mined.0, again, mined.2));
        chain.slot = tip;
        chain.lib = lib;
    }
    let early = !one.step().is_empty();
    chain.lock().unwrap().lib = again;
    assert!(early || one.step() == [Event::Final { item: "a".into() }]);
    early
}

#[test]
fn a_claim_that_a_fork_moved_to_a_later_block_is_not_final_with_its_first_block() {
    assert!(!final_with_the_claim_mined_again("moved-free", 60, 50, 12, "free"));
    assert!(!final_with_the_claim_mined_again("moved-taken", 60, 50, 12, "taken"));
    assert!(!final_with_the_claim_mined_again("moved-restart", 60, 50, 12, "restart"));
    assert!(!final_with_the_claim_mined_again("moved-unseen", 21, 18, 12, "unseen"));
    assert!(!final_with_the_claim_mined_again("moved-long-ago", 1000, 900, 500, "unseen"));
    assert!(!final_with_the_claim_mined_again("moved-past", 40, 30, 12, "unseen"));
}
