use glassworks_net::game::Game;
use glassworks_net::hunt::Answer;
use glassworks_net::lan;
use glassworks_net::relay::{Board, Entry};
use glassworks_net::session::{self, Session};
use glassworks_net::wire::{self, Body};
use std::path::PathBuf;
use std::process::Command;
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex};
use std::time::Duration;

type Failure = Box<dyn std::error::Error>;

const USAGE: &str = "usage: glassworks-local <hunt.json> <store-dir> <name,name,..> [organiser-seed-hex:answer-file | -] <game-command>...
  {name} in the game command is replaced by the player's name";

fn main() -> Result<(), Failure> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let [hunt, store, names, seed, command @ ..] = args.as_slice() else {
        return Err(USAGE.into());
    };
    let (hunt, organiser) = session::open_hunt(&std::fs::read_to_string(hunt)?)
        .ok_or("the hunt file is not signed by its organiser")?;
    let judge = match seed.as_str() {
        "-" => None,
        seed => {
            let (seed, file) = seed.split_once(':').ok_or(USAGE)?;
            let answer: Answer = serde_json::from_str(&std::fs::read_to_string(file)?)?;
            if !answer.fits(&hunt) {
                return Err("this answer does not belong to this hunt".into());
            }
            let seed: [u8; 32] = hex::decode(seed)?
                .try_into()
                .map_err(|_| "a seed is 32 bytes")?;
            Some((ed25519_dalek::SigningKey::from_bytes(&seed), answer))
        }
    };
    let bus: Arc<Mutex<Vec<Arc<Session>>>> = Arc::default();
    let board: Arc<Mutex<Board>> = Arc::default();
    let slow = std::env::var("MEET_MOVE_DELAY_MS").ok();
    let slow = Duration::from_millis(slow.and_then(|ms| ms.parse().ok()).unwrap_or(0));
    let moves = wire::topic(&hunt.world, "move");
    let mut games = Vec::new();
    for name in names.split(',') {
        let (network, packets) = channel();
        let dir = PathBuf::from(store).join(name);
        let session = Session::start(hunt.clone(), organiser.clone(), name, &dir, network)?;
        session.link("local");
        if let Some(config) = lan::Config::from_env() {
            if let Err(error) = session.nearby(config) {
                eprintln!("{name}: no local network path: {error}");
            }
        }
        bus.lock().unwrap().push(Arc::clone(&session));
        let (bus, board) = (Arc::clone(&bus), Arc::clone(&board));
        let (judge, hunt, moves) = (judge.clone(), hunt.clone(), moves.clone());
        std::thread::spawn(move || {
            for packet in packets {
                if packet.topic == moves && !slow.is_zero() {
                    let everyone = bus.lock().unwrap().clone();
                    std::thread::spawn(move || {
                        std::thread::sleep(slow);
                        for one in &everyone {
                            one.from_network(&packet.topic, &packet.bytes, true);
                        }
                    });
                    continue;
                }
                let mut out = vec![packet];
                let claim = hunt.judge(&out[0].bytes);
                let entry = judge.as_ref().zip(claim).and_then(|((_, answer), claim)| {
                    let found = answer.wins(&claim);
                    board.lock().unwrap().add(claim, found).cloned()
                });
                if let Some((
                    (key, answer),
                    Entry {
                        claim,
                        found,
                        place,
                    },
                )) = judge.as_ref().zip(entry)
                {
                    let body = Body::Verdict {
                        world: hunt.world.clone(),
                        hunt: hunt.treasure.clone(),
                        player: claim.player,
                        key: claim.key,
                        found,
                        place,
                        salt: if found {
                            answer.salt.clone()
                        } else {
                            String::new()
                        },
                    };
                    out.push(session::Packet {
                        topic: wire::topic(&hunt.world, "board"),
                        bytes: wire::seal(key, &body),
                    });
                }
                let everyone = bus.lock().unwrap().clone();
                for packet in out {
                    for one in &everyone {
                        one.from_network(&packet.topic, &packet.bytes, true);
                    }
                }
            }
        });
        let mut run = Command::new(&command[0]);
        run.args(command[1..].iter().map(|a| a.replace("{name}", name)));
        games.push(Game::launch(run, session)?);
    }
    let mut results = vec![None; games.len()];
    while results.iter().any(Option::is_none) {
        for (game, result) in games.iter_mut().zip(&mut results) {
            *result = result.or_else(|| game.exit());
        }
        std::thread::sleep(Duration::from_millis(200));
    }
    for (name, session) in names.split(',').zip(bus.lock().unwrap().iter()) {
        println!("NET  {name}: {}", session.summary());
    }
    if results.iter().all(|r| *r == Some(true)) {
        Ok(())
    } else {
        Err("a game ended with an error".into())
    }
}
