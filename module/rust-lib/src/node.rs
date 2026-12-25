use glassworks_net::session::{Packet, Session};
use logos_rust_sdk::LogosError;
use serde_json::{json, Value};
use std::sync::mpsc::Receiver;
use std::sync::Arc;

use crate::delivery_module::DeliveryModuleClient;

fn outcome(result: Result<Value, LogosError>) -> Result<Value, String> {
    opened(result.map_err(|e| e.to_string())?)
}

pub fn opened(mut envelope: Value) -> Result<Value, String> {
    match envelope.get("success").and_then(Value::as_bool) {
        Some(true) => Ok(envelope
            .get_mut("value")
            .map(Value::take)
            .unwrap_or_default()),
        _ => Err(envelope["error"].as_str().unwrap_or("refused").to_owned()),
    }
}

fn note(session: &Session, state: &str) {
    eprintln!("treasure_hunt: {state}");
    session.link(state);
}

fn word(status: &str) -> &'static str {
    if status == "Disconnected" {
        "waiting for other nodes"
    } else {
        "online"
    }
}

fn config() -> String {
    std::env::var("GLASSWORKS_DELIVERY_CONFIG")
        .ok()
        .and_then(|path| std::fs::read_to_string(path).ok())
        .unwrap_or_else(|| json!({ "mode": "Edge", "preset": "logos.dev" }).to_string())
}

fn subscribe(session: &Session) {
    for topic in session.topics() {
        let delivery = crate::modules().delivery_module;
        if let Err(error) = outcome(delivery.subscribe(&topic)) {
            note(session, &format!("cannot listen: {error}"));
            return;
        }
    }
    let status = outcome(crate::modules().delivery_module.get_connection_status());
    note(session, word(status.ok().as_ref().and_then(Value::as_str).unwrap_or("Disconnected")));
}

pub fn connect(session: &Arc<Session>, packets: Receiver<Packet>) -> Result<(), String> {
    let mut delivery = crate::modules().delivery_module;
    let messages = delivery.on_message_received().map_err(|e| e.to_string())?;
    let started = delivery.on_node_started().map_err(|e| e.to_string())?;
    let changes = delivery.on_connection_state_changed().map_err(|e| e.to_string())?;
    let errors = delivery.on_message_error().map_err(|e| e.to_string())?;
    let loser = Arc::clone(session);
    std::thread::spawn(move || {
        for event in errors {
            if let Some(e) = DeliveryModuleClient::decode_message_error(&event) {
                loser.lost(&e.message_hash);
            }
        }
    });
    let watcher = Arc::clone(session);
    std::thread::spawn(move || {
        for event in changes {
            if let Some(e) = DeliveryModuleClient::decode_connection_state_changed(&event) {
                note(&watcher, word(&e.connection_status));
            }
        }
    });
    let inbox = Arc::clone(session);
    std::thread::spawn(move || {
        for event in messages {
            if let Some(m) = DeliveryModuleClient::decode_message_received(&event) {
                inbox.from_network(&m.content_topic, &m.payload, m.source == "live");
            }
        }
    });
    let waiter = Arc::clone(session);
    std::thread::spawn(move || {
        for event in started {
            match DeliveryModuleClient::decode_node_started(&event) {
                Some(e) if e.success => subscribe(&waiter),
                Some(e) => note(&waiter, &format!("cannot start: {}", e.message)),
                None => {}
            }
        }
    });
    let sender = Arc::clone(session);
    std::thread::spawn(move || {
        for packet in packets {
            let sender = Arc::clone(&sender);
            let (topic, bytes) = (packet.topic.clone(), packet.bytes.clone());
            crate::modules()
                .delivery_module
                .send_async(&topic, &bytes, move |result| match outcome(result) {
                    Ok(hash) => sender.sent_as(packet, hash.as_str().unwrap_or_default()),
                    Err(error) => {
                        eprintln!("treasure_hunt: send: {error}");
                        sender.refused(&packet);
                    }
                });
        }
    });
    note(session, "connecting");
    let session = Arc::clone(session);
    std::thread::spawn(move || {
        let delivery = crate::modules().delivery_module;
        if let Err(error) = outcome(delivery.create_node(&config())) {
            eprintln!("treasure_hunt: using the delivery node that is already there: {error}");
            if matches!(outcome(delivery.get_connection_status()), Ok(status) if status != "Disconnected") {
                subscribe(&session);
                return;
            }
        }
        if let Err(error) = outcome(delivery.start()) {
            note(&session, &format!("cannot start: {error}"));
        }
    });
    Ok(())
}
