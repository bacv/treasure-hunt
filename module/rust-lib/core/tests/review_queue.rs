mod common;
use common::*;
use ed25519_dalek::SigningKey;
use glassworks_net::hunt::{self, Answer, Hunt};
use glassworks_net::session::{Packet, Session};
use glassworks_net::wire::{self, PowParams};
use serde_json::{json, Value};
use std::path::Path;
use std::sync::mpsc::{channel, Receiver};
use std::sync::{Arc, Mutex};
use std::time::Duration;

const FAST: PowParams = PowParams { mem_kib: 64, steps: 4 };

fn item(n: u8) -> String {
    hex::encode([n; 32])
}

fn result(n: u8) -> [u8; 32] {
    hunt::work(hunt::item_hash("w", "s", &item(n)), &FAST, |_| true).unwrap()
}

fn the_hunt() -> Hunt {
    let answer = Answer { salt: "5a".repeat(32), key: wire::public_hex(&hunt::item_key(&result(5))) };
    Hunt { world: "w".into(), seed: "s".into(), pow: FAST, treasure: answer.commitment(), hints: Vec::new() }
}

struct Player {
    session: Arc<Session>,
    game: Receiver<Value>,
    _network: Receiver<Packet>,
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

fn start(dir: &Path, chain: &Arc<Mutex<Chain>>) -> Player {
    let organiser = wire::public_hex(&SigningKey::from_bytes(&[9; 32]));
    let (network, sent) = channel();
    let session = Session::start(the_hunt(), organiser, "Ada", dir, network).unwrap();
    session.pay_with(call(chain)).unwrap();
    let (game, heard) = channel();
    session.attach(game);
    Player { session, game: heard, _network: sent }
}

#[test]
fn a_claim_that_waits_for_an_earlier_payment_is_still_paid_after_a_restart() {
    let dir = folder("queued-restart");
    let chain = chain();
    let first = start(&dir, &chain);
    for n in [7, 8] {
        first.session.from_game(&json!({"t": "inspect", "item": item(n)}));
        wait(&first.game, "done", 30).unwrap();
    }
    first.session.from_game(&json!({"t": "claim", "items": [item(7), item(8)]}));
    assert!(wait(&first.game, "paid", 30).is_some());
    std::thread::sleep(Duration::from_secs(4));
    assert_eq!(chain.lock().unwrap().funded, 1, "the second claim waits for the change of the first");
    first.session.close();
    drop(first);

    let second = start(&dir, &chain);
    let welcome = wait(&second.game, "welcome", 5).unwrap();
    let mut heard = Vec::new();
    for _ in 0..6 {
        {
            let mut chain = chain.lock().unwrap();
            chain.mine();
            chain.lib = chain.slot;
        }
        std::thread::sleep(Duration::from_secs(4));
        heard.extend(second.game.try_iter().filter(|m| m["t"] != "work"));
    }
    let funded = chain.lock().unwrap().funded;
    let said = heard.iter().any(|m| (m["t"] == "paid" || m["t"] == "unsent") && m["item"] == item(8));
    assert!(
        funded == 2 || said,
        "the player ordered two claims and saw both as sent; after a restart the second was neither paid \
         (payments made: {funded}) nor reported as not sent. welcome: {}, heard since: {heard:?}",
        welcome["done"]
    );
}
