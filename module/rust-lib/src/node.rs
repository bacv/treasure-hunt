use glassworks_net::session::{Packet, Session};
use logos_rust_sdk::LogosError;
use serde_json::{json, Value};
use std::sync::mpsc::Receiver;
use std::sync::Arc;

use crate::delivery_module::DeliveryModuleClient;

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

fn note(session: &Session, state: &str) {
    eprintln!("treasure_hunt: {state}");
    session.link(state);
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
    note(session, "online");
}

pub fn connect(session: &Arc<Session>, packets: Receiver<Packet>) -> Result<(), String> {
    let mut delivery = crate::modules().delivery_module;
    let messages = delivery.on_message_received().map_err(|e| e.to_string())?;
    let started = delivery.on_node_started().map_err(|e| e.to_string())?;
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
    std::thread::spawn(move || {
        for packet in packets {
            crate::modules()
                .delivery_module
                .send_async(&packet.topic, &packet.bytes, |result| {
                    if let Err(error) = outcome(result) {
                        eprintln!("treasure_hunt: send: {error}");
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
