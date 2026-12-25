use glassworks_net::hunt::Hunt;
use glassworks_net::room::Room;
use glassworks_net::wire::{self, Body};
use logos_rust_sdk::LogosError;
use serde_json::{json, Value};
use std::collections::BTreeMap;
use std::io::{Read, Write};
use std::sync::{Arc, Mutex};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::delivery_module::DeliveryModuleClient;

const KEPT_CLAIMS: usize = 256;
const KINDS: [&str; 3] = ["chat", "move", "claims"];

#[derive(Default)]
pub struct State {
    pub room: Option<Room>,
    pub hunt: Option<Hunt>,
    pub link: String,
    pub claims: Vec<String>,
    pub sent: u64,
    pub failed: u64,
    listening: bool,
    started: bool,
    subscribed: Option<String>,
}

#[derive(Default)]
pub struct Job {
    pub running: Option<(String, u32, u32)>,
    pub done: BTreeMap<String, [u8; 32]>,
    pub run: u64,
}

impl Job {
    pub fn stop(&mut self) {
        self.run += 1;
        self.running = None;
    }

    pub fn json(&self) -> Value {
        json!({
            "running": self.running.as_ref().map(|(item, step, steps)| json!({
                "item": item, "step": step, "steps": steps,
            })),
            "done": self.done.keys().collect::<Vec<_>>(),
        })
    }
}

#[derive(Default)]
pub struct Shared {
    pub state: Mutex<State>,
    pub job: Mutex<Job>,
}

impl Shared {
    fn state(&self) -> std::sync::MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(|e| e.into_inner())
    }
}

pub fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_millis() as u64)
}

pub fn player_key(dir: &str) -> std::io::Result<ed25519_dalek::SigningKey> {
    use std::os::unix::fs::OpenOptionsExt;
    let path = std::path::Path::new(dir).join("player.key");
    if let Ok(seed) = std::fs::read(&path) {
        let seed: [u8; 32] = seed
            .try_into()
            .map_err(|_| std::io::Error::other("player.key is damaged"))?;
        return Ok(ed25519_dalek::SigningKey::from_bytes(&seed));
    }
    let mut seed = [0u8; 32];
    std::fs::File::open("/dev/urandom")?.read_exact(&mut seed)?;
    std::fs::create_dir_all(dir)?;
    std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(&path)?
        .write_all(&seed)?;
    Ok(ed25519_dalek::SigningKey::from_bytes(&seed))
}

fn outcome(result: Result<Value, LogosError>) -> Result<Value, String> {
    let mut envelope = result.map_err(|e| e.to_string())?;
    match envelope.get("success").and_then(Value::as_bool) {
        Some(true) => Ok(envelope
            .get_mut("value")
            .map(Value::take)
            .unwrap_or_default()),
        _ => Err(envelope["error"].as_str().unwrap_or("refused").to_owned()),
    }
}

fn note(shared: &Shared, link: String) {
    eprintln!("glassworks_net: {link}");
    shared.state().link = link;
}

fn subscribe(shared: &Arc<Shared>) {
    let Some(world) = shared.state().room.as_ref().map(|r| r.world.clone()) else {
        return;
    };
    let previous = shared.state().subscribed.replace(world.clone());
    if let Some(previous) = previous.filter(|p| *p != world) {
        for kind in KINDS {
            let topic = wire::topic(&previous, kind);
            if let Err(error) = outcome(crate::modules().delivery_module.unsubscribe(&topic)) {
                eprintln!("glassworks_net: unsubscribe {topic}: {error}");
            }
        }
    }
    for kind in KINDS {
        let delivery = crate::modules().delivery_module;
        let topic = wire::topic(&world, kind);
        if let Err(error) = outcome(delivery.subscribe(&topic)) {
            note(shared, format!("subscribe {topic}: {error}"));
            return;
        }
    }
    note(shared, "online".to_owned());
}

fn receive(shared: &Shared, topic: &str, payload: &[u8], live: bool) {
    let mut state = shared.state();
    let Some(room) = state.room.as_mut() else {
        return;
    };
    let world = room.world.clone();
    if topic == wire::topic(&world, "claims") {
        let claim =
            matches!(wire::open(payload), Some((_, Body::Claim { world: w, .. })) if w == world);
        let text = String::from_utf8_lossy(payload).into_owned();
        if claim && !state.claims.contains(&text) {
            if state.claims.len() == KEPT_CLAIMS {
                state.claims.remove(0);
            }
            state.claims.push(text);
        }
    } else if topic == wire::topic(&world, "chat") || topic == wire::topic(&world, "move") {
        room.receive(payload, live, now_ms());
    }
}

fn listen(shared: &Arc<Shared>) -> Result<(), String> {
    if shared.state().listening {
        return Ok(());
    }
    let mut delivery = crate::modules().delivery_module;
    let messages = delivery.on_message_received().map_err(|e| e.to_string())?;
    let started = delivery.on_node_started().map_err(|e| e.to_string())?;
    shared.state().listening = true;
    let inbox = Arc::clone(shared);
    std::thread::spawn(move || {
        for event in messages {
            if let Some(m) = DeliveryModuleClient::decode_message_received(&event) {
                receive(&inbox, &m.content_topic, &m.payload, m.source == "live");
            }
        }
    });
    let waiter = Arc::clone(shared);
    std::thread::spawn(move || {
        for event in started {
            match DeliveryModuleClient::decode_node_started(&event) {
                Some(e) if e.success => {
                    waiter.state().started = true;
                    subscribe(&waiter);
                }
                Some(e) => note(&waiter, format!("delivery did not start: {}", e.message)),
                None => {}
            }
        }
    });
    Ok(())
}

pub fn connect(shared: &Arc<Shared>, world: &str, preset: &str) -> Result<(), String> {
    listen(shared)?;
    note(shared, format!("connecting to {world}"));
    if shared.state().started {
        let shared = Arc::clone(shared);
        std::thread::spawn(move || subscribe(&shared));
        return Ok(());
    }
    let preset = if preset.is_empty() {
        "logos.dev"
    } else {
        preset
    };
    let config = json!({ "mode": "Edge", "preset": preset }).to_string();
    let shared = Arc::clone(shared);
    crate::modules()
        .delivery_module
        .create_node_async(&config, move |result| {
            if let Err(error) = outcome(result) {
                note(
                    &shared,
                    format!("using the existing delivery node: {error}"),
                );
                let shared = Arc::clone(&shared);
                std::thread::spawn(move || {
                    let delivery = crate::modules().delivery_module;
                    match outcome(delivery.get_connection_status()) {
                        Ok(status) if status != "Disconnected" => subscribe(&shared),
                        _ => start(shared),
                    }
                });
                return;
            }
            start(Arc::clone(&shared));
        });
    Ok(())
}

fn start(shared: Arc<Shared>) {
    crate::modules().delivery_module.start_async(move |result| {
        if let Err(error) = outcome(result) {
            note(&shared, format!("delivery start: {error}"));
        }
    });
}

pub fn send(shared: &Arc<Shared>, topic: String, bytes: Vec<u8>) {
    let shared = Arc::clone(shared);
    crate::modules()
        .delivery_module
        .send_async(&topic, &bytes, move |result| match outcome(result) {
            Ok(_) => shared.state().sent += 1,
            Err(error) => {
                eprintln!("glassworks_net: send: {error}");
                shared.state().failed += 1;
            }
        });
}
