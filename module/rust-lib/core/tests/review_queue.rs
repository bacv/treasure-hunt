mod common;
use common::*;
use ed25519_dalek::SigningKey;
use glassworks_net::hunt::{self, Answer, Hunt};
use glassworks_net::pay::Payer;
use glassworks_net::session::{Packet, Session};
use glassworks_net::wire::{self, PowParams};
use serde_json::{json, Value};
use std::path::Path;
use std::sync::mpsc::{channel, Receiver};
use std::sync::{Arc, Mutex};
use std::time::Duration;

const FAST: PowParams = PowParams {
    mem_kib: 64,
    steps: 4,
};

fn item(n: u8) -> String {
    hex::encode([n; 32])
}

fn result(n: u8) -> [u8; 32] {
    hunt::work(hunt::item_hash("w", "s", &item(n)), &FAST, |_| true).unwrap()
}

fn the_hunt() -> Hunt {
    let answer = Answer {
        salt: "5a".repeat(32),
        key: wire::public_hex(&hunt::item_key(&result(5))),
    };
    Hunt {
        world: "w".into(),
        seed: "s".into(),
        pow: FAST,
        treasure: answer.commitment(),
        hints: Vec::new(),
    }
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
    start_with(dir, call(chain))
}

fn start_with(dir: &Path, node: glassworks_net::pay::Call) -> Player {
    let organiser = wire::public_hex(&SigningKey::from_bytes(&[9; 32]));
    let (network, sent) = channel();
    let session = Session::start(the_hunt(), organiser, "Ada", dir, network).unwrap();
    session.pay_with(node).unwrap();
    let (game, heard) = channel();
    session.attach(game);
    Player {
        session,
        game: heard,
        _network: sent,
    }
}

#[test]
fn a_claim_that_waits_for_an_earlier_payment_is_still_paid_after_a_restart() {
    let dir = folder("queued-restart");
    let chain = chain();
    let first = start(&dir, &chain);
    for n in [7, 8] {
        first
            .session
            .from_game(&json!({"t": "inspect", "item": item(n)}));
        wait(&first.game, "done", 30).unwrap();
    }
    first
        .session
        .from_game(&json!({"t": "claim", "items": [item(7), item(8)]}));
    assert!(wait(&first.game, "paid", 30).is_some());
    std::thread::sleep(Duration::from_secs(4));
    assert_eq!(
        chain.lock().unwrap().funded,
        1,
        "the second claim waits for the change of the first"
    );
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
    let said = heard
        .iter()
        .any(|m| (m["t"] == "paid" || m["t"] == "unsent") && m["item"] == item(8));
    assert!(
        funded == 2 || said,
        "the player ordered two claims and saw both as sent; after a restart the second was neither paid \
         (payments made: {funded}) nor reported as not sent. welcome: {}, heard since: {heard:?}",
        welcome["done"]
    );
}

#[test]
fn a_claim_ordered_while_an_earlier_one_is_being_paid_survives_closing_the_game() {
    use std::sync::atomic::{AtomicBool, Ordering};
    let dir = folder("ordered-during-payment");
    let chain = chain();
    let answered = Arc::new(AtomicBool::new(false));
    let (node, gate) = (call(&chain), Arc::clone(&answered));
    let slow_node = Box::new(move |method: &str, args: Value| {
        while method == "wallet_fund_tx" && !gate.load(Ordering::SeqCst) {
            std::thread::sleep(Duration::from_millis(20));
        }
        node(method, args)
    });
    let first = start_with(&dir, slow_node);
    for n in [7, 8] {
        first
            .session
            .from_game(&json!({"t": "inspect", "item": item(n)}));
        wait(&first.game, "done", 30).unwrap();
    }
    first
        .session
        .from_game(&json!({"t": "claim", "items": [item(7), item(8)]}));
    assert!(wait(&first.game, "sent", 5).is_some() && wait(&first.game, "sent", 5).is_some());
    std::thread::sleep(Duration::from_secs(1));
    let saved = std::fs::read_dir(&dir)
        .unwrap()
        .flatten()
        .map(|f| f.path())
        .find(|p| p.extension().is_some_and(|e| e == "queue"));
    first.session.close();
    drop(first);
    answered.store(true, Ordering::SeqCst);
    std::thread::sleep(Duration::from_secs(1));
    assert_eq!(
        chain.lock().unwrap().funded,
        1,
        "the first claim was paid as the game closed"
    );

    let second = start(&dir, &chain);
    let welcome = wait(&second.game, "welcome", 5).unwrap();
    let mut heard = Vec::new();
    for _ in 0..4 {
        {
            let mut chain = chain.lock().unwrap();
            chain.mine();
            chain.lib = chain.slot;
        }
        std::thread::sleep(Duration::from_secs(4));
        heard.extend(second.game.try_iter().filter(|m| m["t"] != "work"));
    }
    let funded = chain.lock().unwrap().funded;
    let said = heard
        .iter()
        .any(|m| (m["t"] == "paid" || m["t"] == "unsent") && m["item"] == item(8));
    assert!(
        funded == 2 || said,
        "the player ordered two claims and saw both as sent; the game was closed while the node funded the first; \
         after a restart the second was neither paid (payments made: {funded}) nor reported as not sent. \
         waiting file when the game closed: {saved:?}, welcome: {}, heard since: {heard:?}",
        welcome["done"]
    );
}

#[test]
fn a_claim_without_a_payment_record_is_reported_once_and_never_paid_by_itself() {
    let dir = folder("no-record");
    let chain = chain();
    let first = start(&dir, &chain);
    first
        .session
        .from_game(&json!({"t": "inspect", "item": item(7)}));
    wait(&first.game, "done", 30).unwrap();
    first
        .session
        .from_game(&json!({"t": "claim", "items": [item(7)]}));
    assert!(wait(&first.game, "paid", 30).is_some());
    first.session.close();
    drop(first);
    std::thread::sleep(Duration::from_secs(4));
    for file in std::fs::read_dir(&dir)
        .unwrap()
        .flatten()
        .map(|file| file.path())
    {
        if file.to_string_lossy().contains(".paid.") {
            std::fs::remove_file(file).unwrap();
        }
    }

    let organiser = wire::public_hex(&SigningKey::from_bytes(&[9; 32]));
    let unseen = Session::start(the_hunt(), organiser, "Ada", &dir, channel().0).unwrap();
    unseen.pay_with(call(&chain)).unwrap();
    unseen.close();
    drop(unseen);

    let second = start(&dir, &chain);
    assert_eq!(
        wait(&second.game, "welcome", 5).unwrap()["done"][0]["state"],
        "worked"
    );
    assert_eq!(wait(&second.game, "unsent", 5).unwrap()["item"], item(7));
    std::thread::sleep(Duration::from_secs(4));
    second.session.close();
    let third = start(&dir, &chain);
    assert!(wait(&third.game, "unsent", 4).is_none());
    assert_eq!(chain.lock().unwrap().funded, 1);
}

#[test]
fn after_a_damaged_payments_file_old_payments_are_known_and_nothing_is_paid_by_itself() {
    let chain = chain();
    let path = folder("damaged").join("x.paid.json");
    let mut payer = Payer::open(path.clone(), call(&chain)).unwrap();
    payer.order("a".into(), b"claim a".to_vec());
    payer.step();
    chain.lock().unwrap().mine();
    payer.step();
    payer.order("b".into(), b"claim b".to_vec());
    payer.order("c".into(), b"claim c".to_vec());
    payer.step();
    assert!(payer.knows("a") && payer.knows("b") && payer.waits("c"));
    let paid = chain.lock().unwrap().funded;
    drop(payer);
    let whole = std::fs::read(&path).unwrap();
    std::fs::write(&path, &whole[..whole.len() / 2]).unwrap();
    let mut payer = Payer::open(path.clone(), call(&chain)).unwrap();
    assert!(
        payer.knows("a"),
        "the copy before the last change still knows the first payment"
    );
    assert!(!payer.waits("c"));
    for _ in 0..5 {
        payer.step();
        chain.lock().unwrap().mine();
    }
    assert_eq!(chain.lock().unwrap().funded, paid);
    assert!(path.with_extension("damaged").exists());
    drop(payer);
    assert!(Payer::open(path, call(&chain)).unwrap().knows("a"));
}
