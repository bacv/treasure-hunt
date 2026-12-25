use glassworks_net::hunt::{Answer, Hunt};
use glassworks_net::session::Session;
use glassworks_net::wire::PowParams;
use serde_json::{json, Value};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::channel;
use std::sync::Arc;

#[test]
#[ignore = "open review finding"]
fn saves_from_two_threads_never_leave_a_broken_progress_file() {
    let dir = std::env::temp_dir().join(format!("review-pay-{}-race", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let answer = Answer { salt: "5a".repeat(32), key: "ab".repeat(32) };
    let hunt = Hunt {
        world: "w".into(),
        seed: "s".into(),
        pow: PowParams { mem_kib: 64, steps: 4 },
        treasure: answer.commitment(),
        hints: Vec::new(),
    };
    let (network, _sent) = channel();
    let session = Session::start(hunt, "00".repeat(32), "Ada", &dir, network).unwrap();
    let stop = Arc::new(AtomicBool::new(false));
    let writers: Vec<_> = ["a", "a much longer name here"]
        .into_iter()
        .map(|name| {
            let (session, stop) = (Arc::clone(&session), Arc::clone(&stop));
            std::thread::spawn(move || {
                while !stop.load(Ordering::Relaxed) {
                    session.from_game(&json!({"t": "name", "name": name}));
                }
            })
        })
        .collect();
    let end = std::time::Instant::now() + std::time::Duration::from_secs(6);
    let (mut reads, mut empty, mut mixed) = (0u32, 0u32, Vec::new());
    while std::time::Instant::now() < end && mixed.len() < 3 {
        if let Ok(bytes) = std::fs::read(dir.join("w.json")) {
            reads += 1;
            if serde_json::from_slice::<Value>(&bytes).is_err() {
                if bytes.is_empty() {
                    empty += 1;
                } else {
                    mixed.push(String::from_utf8_lossy(&bytes).into_owned());
                }
            }
        }
    }
    stop.store(true, Ordering::Relaxed);
    for writer in writers {
        writer.join().unwrap();
    }
    session.close();
    assert!(
        empty == 0 && mixed.is_empty(),
        "of {reads} reads of w.json {empty} were empty and {} were two saves mixed, for example {:?}; such a file is read as no progress at all on the next start",
        mixed.len(),
        mixed.first()
    );
}
