mod common;
use common::*;
use glassworks_net::pay::Event;
use glassworks_net::post::Post;
use serde_json::json;

fn is_final(events: &[Event]) -> bool {
    events.iter().any(|event| matches!(event, Event::Final { .. }))
}

#[test]
fn a_claim_is_not_final_when_someone_else_took_its_channel_first() {
    let chain = chain();
    let path = folder("squat").join("paid.json");
    let mut payer = payer(&chain, &path);
    payer.order("a".into(), b"claim".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    {
        let mut chain = chain.lock().unwrap();
        let seen_in_mempool = chain.pool[0].clone();
        let squatter = "66".repeat(32);
        let slot = chain.slot + 1;
        chain
            .channels
            .insert(channel_of(&seen_in_mempool), (squatter, slot, "ab".repeat(32)));
        chain.mine();
        assert_eq!(chain.balance(), 50_000, "the victim's transaction was dropped, nothing was paid");
    }
    let mut events = Vec::new();
    for _ in 0..40 {
        events.extend(payer.step());
        let mut chain = chain.lock().unwrap();
        chain.mine();
        chain.lib = chain.slot;
    }
    let ours = chain
        .lock()
        .unwrap()
        .channels
        .values()
        .filter(|(key, _, _)| *key != "66".repeat(32))
        .count();
    assert!(
        !(is_final(&events) && ours == 0),
        "the player is told the claim is final, but no channel on the chain belongs to the claim's key: {events:?}"
    );
    assert!(is_final(&events), "the claim is sent again in another channel: {events:?}");
    let chain = chain.lock().unwrap();
    assert_eq!((chain.channels.len(), chain.balance()), (2, 50_000 - 1700));
}

#[test]
#[ignore = "open review finding"]
fn a_claim_that_can_still_be_mined_is_not_forgotten_and_paid_twice() {
    let chain = chain();
    let path = folder("twice").join("paid.json");
    let mut payer = payer(&chain, &path);
    payer.order("a".into(), b"claim".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    chain.lock().unwrap().wallet_lags = true;
    let events: Vec<_> = (0..12).flat_map(|_| payer.step()).collect();
    {
        let mut chain = chain.lock().unwrap();
        chain.wallet_lags = false;
        chain.mine();
        assert_eq!(chain.channels.len(), 1, "the first transaction was mined after all");
    }
    if events.iter().any(|event| matches!(event, Event::Unsent { .. })) {
        payer.order("a".into(), b"claim".to_vec());
    }
    for _ in 0..4 {
        payer.step();
        chain.lock().unwrap().mine();
    }
    let chain = chain.lock().unwrap();
    assert_eq!(
        (chain.funded, chain.channels.len(), chain.balance()),
        (1, 1, 50_000 - 1700),
        "one claim must cost one fee; told the player: {events:?}"
    );
}

#[test]
#[ignore = "open review finding"]
fn a_short_fork_does_not_make_the_next_claim_forgotten_and_paid_twice() {
    let chain = chain();
    let path = folder("fork").join("paid.json");
    let mut payer = payer(&chain, &path);
    payer.order("a".into(), b"one".to_vec());
    payer.order("b".into(), b"two".to_vec());
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    chain.lock().unwrap().mine();
    assert!(matches!(&payer.step()[..], [Event::Paid { .. }]));
    {
        let mut chain = chain.lock().unwrap();
        chain.channels.clear();
        chain.notes = std::collections::BTreeMap::from([(NOTE.to_owned(), 50_000)]);
    }
    let events: Vec<_> = (0..12).flat_map(|_| payer.step()).collect();
    {
        let mut chain = chain.lock().unwrap();
        chain.mine();
        assert_eq!(chain.channels.len(), 2, "after the fork both transactions were mined again");
    }
    for event in &events {
        if let Event::Unsent { item, .. } = event {
            payer.order(item.clone(), b"two".to_vec());
        }
    }
    for _ in 0..4 {
        payer.step();
        chain.lock().unwrap().mine();
    }
    let chain = chain.lock().unwrap();
    assert_eq!(
        (chain.funded, chain.channels.len(), chain.balance()),
        (2, 2, 50_000 - 2 * 1700),
        "two claims must cost two fees; told the player: {events:?}"
    );
}

#[test]
fn final_is_only_said_when_the_block_with_the_claim_is_final() {
    let chain = chain();
    let path = folder("depth").join("paid.json");
    let mut payer = payer(&chain, &path);
    payer.order("a".into(), b"claim".to_vec());
    payer.step();
    let tx = chain.lock().unwrap().pool[0].clone();
    {
        let mut chain = chain.lock().unwrap();
        chain.slot = 9;
        chain.mine();
    }
    assert_eq!(payer.step(), []);
    {
        let mut chain = chain.lock().unwrap();
        chain.down = true;
    }
    assert_eq!(payer.step(), []);
    {
        let mut chain = chain.lock().unwrap();
        chain.channels.clear();
        chain.notes = std::collections::BTreeMap::from([(NOTE.to_owned(), 50_000)]);
        chain.slot = 49;
        chain.pool = vec![tx];
        chain.mine();
        chain.lib = 20;
        chain.down = false;
        assert_eq!(chain.channels.values().next().unwrap().1, 50);
    }
    let events = payer.step();
    assert!(
        !is_final(&events),
        "the claim is in the block of slot 50, the last final slot is 20, and the player is told it is final"
    );
}

#[test]
#[ignore = "open review finding"]
fn signing_refuses_a_fee_that_takes_the_whole_note() {
    let post = Post::new(b"claim", [7; 32], WALLET);
    let request = post.fund_request(10_000);
    let funded = json!({"funded_tx": {"ops": [request["tx_builder"]["mantle_tx"]["ops"][0],
        {"opcode": 0, "payload": {"inputs": [NOTE, "02".repeat(32), "03".repeat(32)], "outputs": []}}]},
        "transfer_proof": {"ZkSig": {}}});
    assert!(
        post.sign(&funded).is_err(),
        "Post::sign signed a transaction that spends three notes and returns no change"
    );
}
