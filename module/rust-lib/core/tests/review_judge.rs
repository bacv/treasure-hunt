use ed25519_dalek::SigningKey;
use glassworks_net::hunt::{self, Answer, Hunt};
use glassworks_net::relay::{Board, Limits, Relay};
use glassworks_net::session::Session;
use glassworks_net::wire::{self, Body, PowParams};
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::sync::mpsc::{channel, Receiver};
use std::time::Duration;

const FAST: PowParams = PowParams {
    mem_kib: 64,
    steps: 4,
};

fn item(n: u8) -> String {
    hex::encode([n; 32])
}

fn solve(n: u8) -> [u8; 32] {
    hunt::work(hunt::item_hash("w", "s", &item(n)), &FAST, |_| true).unwrap()
}

fn organiser() -> SigningKey {
    SigningKey::from_bytes(&[9; 32])
}

fn player(n: u32) -> SigningKey {
    let mut seed = [3; 32];
    seed[..4].copy_from_slice(&n.to_le_bytes());
    SigningKey::from_bytes(&seed)
}

fn name(n: u32) -> String {
    wire::public_hex(&player(n))
}

fn answer(treasure: u8, salt: &str) -> Answer {
    Answer {
        salt: salt.repeat(32),
        key: wire::public_hex(&hunt::item_key(&solve(treasure))),
    }
}

fn hunt_of(answer: &Answer) -> Hunt {
    Hunt {
        world: "w".into(),
        seed: "s".into(),
        pow: FAST,
        treasure: answer.commitment(),
        hints: vec![],
    }
}

fn judge(answer: &Answer) -> Relay {
    let hunt = hunt_of(answer);
    let mut relay = Relay::new(hunt.clone(), answer.clone(), organiser(), Limits::default());
    assert!(relay.finalized(&hunt.seal(&organiser())).is_none());
    relay
}

fn verdicts(relay: &mut Relay) -> Vec<(String, bool, u32, Vec<u8>)> {
    let mut told = Vec::new();
    while let Some((n, bytes)) = relay.verdict(0) {
        relay.told(n, 0);
        let Some((_, Body::Verdict { player, found, place, .. })) = wire::open(&bytes) else {
            panic!("not a verdict");
        };
        told.push((player, found, place, bytes));
    }
    told
}

fn wait(from: &Receiver<Value>, kind: &str) -> Value {
    loop {
        let message = from.recv_timeout(Duration::from_secs(20)).expect(kind);
        if message["t"] == kind {
            return message;
        }
    }
}

#[test]
#[ignore = "open review finding"]
fn f1_a_bot_that_worked_every_item_cannot_overtake_a_claim_it_saw_in_the_mempool() {
    let answer = answer(7, "5a");
    let mut relay = judge(&answer);
    let victim = hunt::claim("w", &player(1), &solve(7));

    let table: BTreeMap<String, [u8; 32]> = (0..20u8)
        .map(|n| (wire::public_hex(&hunt::item_key(&solve(n))), solve(n)))
        .collect();
    let seen: Value = serde_json::from_slice(&victim).unwrap();
    let body: Value = serde_json::from_str(seen["b"].as_str().unwrap()).unwrap();
    let result = table[body["key"].as_str().unwrap()];
    let copy = hunt::claim("w", &player(666), &result);

    relay.finalized(&copy);
    relay.finalized(&victim);
    let first = verdicts(&mut relay)
        .into_iter()
        .find(|(_, found, place, _)| *found && *place == 1)
        .unwrap();
    assert_eq!(
        first.0,
        name(1),
        "the bot never chose this item, it copied the choice of the player it saw, and it is named the finder"
    );
}

#[test]
#[ignore = "open review finding"]
fn f2_claims_that_took_no_work_cannot_hold_back_the_verdict_of_the_winner() {
    let answer = answer(7, "5a");
    let mut relay = judge(&answer);
    const JUNK: u32 = 3000;
    for n in 0..JUNK {
        let mut never_worked = [0u8; 32];
        never_worked[..4].copy_from_slice(&n.to_le_bytes());
        let junk = hunt::claim("w", &player(666), &never_worked);
        assert!(
            relay.finalized(&junk).is_some(),
            "a key of no item is judged like a worked item"
        );
    }
    relay.finalized(&hunt::claim("w", &player(1), &solve(7)));
    let mut sent_before_the_winner = 0;
    loop {
        let (n, bytes) = relay.verdict(0).unwrap();
        relay.told(n, 0);
        if matches!(wire::open(&bytes), Some((_, Body::Verdict { found: true, .. }))) {
            break;
        }
        sent_before_the_winner += 1;
    }
    assert!(
        sent_before_the_winner < 10,
        "{sent_before_the_winner} verdicts for claims without work are sent, one at a time, before the winner is announced"
    );
}

#[test]
#[ignore = "open review finding"]
fn f3_a_restart_of_the_judge_whose_saved_count_is_ahead_of_the_chain_still_announces_the_winner() {
    let answer = answer(7, "5a");
    let hunt = hunt_of(&answer);
    let mut relay = Relay::new(hunt.clone(), answer, organiser(), Limits::default());
    relay
        .restore(&json!({"treasure": hunt.treasure, "told": 5000, "waiting": []}))
        .unwrap();
    relay.finalized(&hunt.seal(&organiser()));
    relay.finalized(&hunt::claim("w", &player(1), &solve(7)));
    assert_eq!(relay.board().entries().len(), 1);
    assert!(
        relay.verdict(0).is_some(),
        "judge.rs without `interim` never calls Relay::view, so `told` stays at 5000 and the first 3976 claims of the chain it now reads get no verdict"
    );
}

#[test]
#[ignore = "open review finding"]
fn f4_a_claim_made_for_an_earlier_hunt_in_the_same_building_is_not_a_claim_of_this_hunt() {
    let (first, second) = (answer(3, "5a"), answer(7, "6b"));
    assert_ne!(hunt_of(&first).treasure, hunt_of(&second).treasure);
    let old_claim = hunt::claim("w", &player(1), &solve(7));
    assert!(judge(&first).finalized(&old_claim).is_some());
    let mut now = judge(&second);
    let replayed = now.finalized(&old_claim).cloned();
    assert_eq!(
        replayed.map(|entry| (entry.found, entry.place)),
        None,
        "anyone can inscribe again the claim a player paid for in the earlier hunt, and that player is named the finder of this one"
    );
}

#[test]
#[ignore = "open review finding"]
fn f5_a_verdict_of_an_earlier_hunt_cannot_be_replayed_to_hide_the_treasure_of_this_hunt() {
    let (first, second) = (answer(3, "5a"), answer(7, "6b"));
    let dir = std::env::temp_dir().join(format!("review-judge-{}-f5", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let (network, _sent) = channel();
    let session = Session::start(
        hunt_of(&second),
        wire::public_hex(&organiser()),
        "Ada",
        &dir,
        network,
    )
    .unwrap();
    let (game, heard) = channel();
    session.attach(game);
    let me = wait(&heard, "welcome")["me"].as_str().unwrap().to_owned();
    let key = SigningKey::from_bytes(&<[u8; 32]>::try_from(std::fs::read(dir.join("player.key")).unwrap()).unwrap());
    assert_eq!(wire::public_hex(&key), me);

    let mut earlier = judge(&first);
    earlier.finalized(&hunt::claim("w", &key, &solve(7)));
    let old = verdicts(&mut earlier).remove(0);
    assert!(!old.1);

    session.from_game(&json!({"t": "inspect", "item": item(7)}));
    assert_eq!(wait(&heard, "done")["state"], "worked");
    session.from_network(&wire::topic("w", "board"), &old.3, true);
    let shown = heard.recv_timeout(Duration::from_millis(500)).ok();

    let mut current = judge(&second);
    current.finalized(&hunt::claim("w", &key, &solve(7)));
    let real = verdicts(&mut current).remove(0);
    assert!(real.1);
    session.from_network(&wire::topic("w", "board"), &real.3, true);
    let winning = heard.recv_timeout(Duration::from_millis(500)).ok();
    session.close();
    let _ = std::fs::remove_dir_all(&dir);
    assert_eq!(
        (shown.map(|v| v["found"].clone()), winning.map(|v| v["found"].clone())),
        (None, Some(json!(true))),
        "left: what the game was shown for the replayed verdict of the other hunt, then for the real winning verdict"
    );
}

#[test]
#[ignore = "open review finding"]
fn f6_the_judge_and_the_public_read_command_name_the_same_winner() {
    let answer = answer(7, "5a");
    let hunt = hunt_of(&answer);
    let mut padded = hunt::claim("w", &player(1), &solve(7));
    padded.push(b' ');
    let chain = [padded, hunt::claim("w", &player(2), &solve(7))];

    let mut relay = judge(&answer);
    let mut board = Board::default();
    for inscription in &chain {
        relay.finalized(inscription);
        if let Some(claim) = hunt.judge(inscription) {
            let found = answer.wins(&claim);
            board.add(claim, found);
        }
    }
    let winner = |entries: &[glassworks_net::relay::Entry]| {
        entries
            .iter()
            .find(|entry| entry.found && entry.place == 1)
            .map(|entry| entry.claim.player.clone())
    };
    assert_eq!(
        winner(relay.board().entries()),
        winner(board.entries()),
        "left: the judge (Relay::finalized), right: `glassworks-chain read` (Hunt::judge + Board::add, chain/src/main.rs:162)"
    );
}

#[test]
#[ignore = "open review finding"]
fn f7_a_claim_has_exactly_one_spelling() {
    let answer = answer(7, "5a");
    let mut relay = judge(&answer);
    let claim = hunt::claim("w", &player(1), &solve(7));
    let mut envelope: Value = serde_json::from_slice(&claim).unwrap();
    envelope["s"] = json!(envelope["s"].as_str().unwrap().to_uppercase());
    let respelled = serde_json::to_vec(&envelope).unwrap();
    assert_ne!(respelled, claim);
    assert!(
        relay.finalized(&respelled).is_none(),
        "the signature may be written in upper case by anyone, so the bytes are not unique"
    );
}
