mod common;
use common::*;
use ed25519_dalek::SigningKey;
use glassworks_net::hunt::{self, Answer, Hunt};
use glassworks_net::post::Post;
use glassworks_net::relay::Board;
use glassworks_net::session::{Packet, Session};
use glassworks_net::wire::{self, Body, PowParams};
use serde_json::{json, Value};
use std::path::Path;
use std::sync::mpsc::{channel, Receiver};
use std::sync::Arc;
use std::time::Duration;

const FAST: PowParams = PowParams { mem_kib: 64, steps: 4 };

fn item(n: u8) -> String {
    hex::encode([n; 32])
}

fn result(n: u8) -> [u8; 32] {
    hunt::work(hunt::item_hash("w", "s", &item(n)), &FAST, |_| true).unwrap()
}

fn key(n: u8) -> String {
    wire::public_hex(&hunt::item_key(&result(n)))
}

fn answer(treasure: u8, salt: &str) -> Answer {
    Answer { salt: salt.repeat(32), key: key(treasure) }
}

fn hunt_with(treasure: u8, salt: &str) -> Hunt {
    Hunt {
        world: "w".into(),
        seed: "s".into(),
        pow: FAST,
        treasure: answer(treasure, salt).commitment(),
        hints: Vec::new(),
    }
}

fn organiser() -> SigningKey {
    SigningKey::from_bytes(&[9; 32])
}

struct Player {
    session: Arc<Session>,
    game: Receiver<Value>,
    _network: Receiver<Packet>,
    me: String,
}

fn wait(from: &Receiver<Value>, kind: &str, seconds: u64) -> Option<Value> {
    let end = std::time::Instant::now() + Duration::from_secs(seconds);
    loop {
        let left = end.checked_duration_since(std::time::Instant::now())?;
        let message = from.recv_timeout(left).ok()?;
        if message["t"] == kind {
            return Some(message);
        }
    }
}

fn join(hunt: Hunt, dir: &Path) -> Player {
    let (network, sent) = channel();
    let session = Session::start(hunt, wire::public_hex(&organiser()), "Ada", dir, network).unwrap();
    let (game, heard) = channel();
    session.attach(game);
    let me = wait(&heard, "welcome", 5).unwrap()["me"].as_str().unwrap().to_owned();
    Player { session, game: heard, _network: sent, me }
}

fn states(player: &Player) -> Value {
    let (game, heard) = channel();
    player.session.attach(game);
    wait(&heard, "welcome", 5).unwrap()["done"].clone()
}

#[test]
fn a_new_hunt_in_the_same_world_can_claim_an_item_that_was_claimed_in_the_last_hunt() {
    let dir = folder("rehunt");
    let chain = chain();
    let first = join(hunt_with(5, "5a"), &dir);
    first.session.pay_with(call(&chain)).unwrap();
    first.session.from_game(&json!({"t": "inspect", "item": item(7)}));
    wait(&first.game, "done", 20).unwrap();
    first.session.from_game(&json!({"t": "claim", "items": [item(7)]}));
    assert!(wait(&first.game, "paid", 20).is_some());
    {
        let mut chain = chain.lock().unwrap();
        chain.mine();
        chain.lib = chain.slot;
    }
    assert!(wait(&first.game, "final", 20).is_some());
    first.session.close();
    drop(first);

    let second = join(hunt_with(7, "6b"), &dir);
    second.session.pay_with(call(&chain)).unwrap();
    second.session.from_game(&json!({"t": "inspect", "item": item(7)}));
    assert_eq!(wait(&second.game, "done", 20).unwrap()["state"], "worked");
    second.session.from_game(&json!({"t": "claim", "items": [item(7)]}));
    let paid = wait(&second.game, "paid", 12);
    let funded = chain.lock().unwrap().funded;
    assert!(
        paid.is_some() && funded == 2,
        "the treasure of the new hunt was claimed, the game shows {} and nothing was paid or posted (payments made: {funded})",
        states(&second)[0]["state"]
    );
}

#[test]
fn a_verdict_of_an_earlier_hunt_in_the_same_world_does_not_mark_the_item_empty() {
    let dir = folder("old-verdict");
    let player = join(hunt_with(7, "6b"), &dir);
    player.session.from_game(&json!({"t": "inspect", "item": item(7)}));
    wait(&player.game, "done", 20).unwrap();
    let from_the_last_hunt = Body::Verdict {
        world: "w".into(),
        hunt: hunt_with(5, "5a").treasure,
        player: player.me.clone(),
        key: key(7),
        found: false,
        place: 3,
        salt: String::new(),
    };
    let replayed = wire::seal(&organiser(), &from_the_last_hunt);
    player.session.from_network(&wire::topic("w", "board"), &replayed, false);
    assert_eq!(
        states(&player)[0]["state"], "worked",
        "item 7 is the treasure of this hunt and was never claimed in it, yet a replayed verdict of the last hunt marks it"
    );
}

#[test]
fn a_claim_of_an_earlier_hunt_is_not_a_claim_of_this_hunt() {
    let player = SigningKey::from_bytes(&[1; 32]);
    let old = hunt_with(5, "5a").claim(&player, &result(7));
    assert!(hunt_with(5, "5a").judge(&old).is_some());
    assert_eq!(
        hunt_with(7, "6b").judge(&old),
        None,
        "a claim that was public in the last hunt is a valid, winning claim of the new hunt"
    );
}

#[test]
#[ignore = "open review finding"]
fn a_rival_who_reads_the_mempool_cannot_get_in_front_with_the_same_item() {
    let wallet = "03".to_owned() + &"00".repeat(31);
    let (victim, rival) = (SigningKey::from_bytes(&[1; 32]), SigningKey::from_bytes(&[2; 32]));
    let hunt = hunt_with(7, "6b");
    let claim = hunt.claim(&victim, &result(7));
    let request = Post::new(&claim, [3; 32], &wallet).fund_request(10_000);

    let gossiped = request["tx_builder"]["mantle_tx"]["ops"][0]["payload"]["inscription"]
        .as_str()
        .unwrap();
    let gossiped = hex::decode(gossiped).unwrap();
    let table: Vec<(String, [u8; 32])> = (0..10).map(|n| (key(n), result(n))).collect();
    let envelope: Value = serde_json::from_slice(&gossiped).unwrap();
    let body: Value = serde_json::from_str(envelope["b"].as_str().unwrap()).unwrap();
    let copied = table
        .iter()
        .find(|(key, _)| body["key"] == key.as_str())
        .map(|(_, result)| hunt.claim(&rival, result));

    let mut board = Board::default();
    let answer = answer(7, "6b");
    for bytes in copied.iter().chain([&claim]) {
        let claim = hunt.judge(bytes).unwrap();
        let found = answer.wins(&claim);
        board.add(claim, found);
    }
    let first = &board.entries()[0];
    assert_eq!(
        (first.claim.player.as_str(), first.found, first.place),
        (wire::public_hex(&victim).as_str(), true, 1),
        "the rival never chose an item: it matched the key in the victim's unmined transaction against its table of worked items"
    );
}

#[test]
#[ignore = "open review finding"]
fn a_payments_file_cut_short_by_a_crash_does_not_stop_the_hunt_for_good() {
    let dir = folder("cut");
    let player = join(hunt_with(7, "6b"), &dir);
    let name = format!("w.{}.paid.json", &hunt_with(7, "6b").treasure[..16]);
    std::fs::write(dir.join(name), b"").unwrap();
    let opened = player.session.pay_with(call(&chain()));
    assert!(
        opened.is_ok(),
        "launch() fails on every start: cannot read the payments: {}",
        opened.err().map(|e| e.to_string()).unwrap_or_default()
    );
}
