mod node;

use glassworks_net::hunt::{self, Hunt};
use glassworks_net::room::{Budget, Pose, Room};
use glassworks_net::wire;
use node::Shared;
use std::sync::{Arc, MutexGuard};

pub trait GlassworksNetModule: Send + 'static {
    fn join(&mut self, world: String, name: String, preset: String) -> String;
    fn say(&mut self, text: String) -> bool;
    fn place(&mut self, x: f64, y: f64, z: f64, yaw: f64, anim: i64) -> bool;
    fn leave(&mut self) -> bool;
    fn snapshot(&mut self) -> String;
    fn load_hunt(&mut self, announcement: String, organiser: String) -> bool;
    fn inspect(&mut self, item: String) -> String;
    fn cancel(&mut self) -> bool;
    fn claim(&mut self, item: String) -> String;
    fn on_context_ready(&mut self, _context: &RustModuleContext) {}
}

include!(concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/generated/provider_gen.rs"
));

#[derive(Default)]
struct GlassworksNet {
    shared: Arc<Shared>,
}

impl GlassworksNet {
    fn state(&self) -> MutexGuard<'_, node::State> {
        self.shared.state.lock().unwrap_or_else(|e| e.into_inner())
    }
}

impl GlassworksNetModule for GlassworksNet {
    fn join(&mut self, world: String, name: String, preset: String) -> String {
        let plain = |c: char| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-';
        if world.is_empty() || world.len() > 32 || !world.chars().all(plain) {
            return "a world is 1 to 32 characters of a-z, 0-9 and -".to_owned();
        }
        if self.state().room.is_some() {
            return "already joined".to_owned();
        }
        let Some(context) = context() else {
            return "the module has no context yet".to_owned();
        };
        let key = match node::player_key(&context.instance_persistence_path) {
            Ok(key) => key,
            Err(error) => return format!("no player key: {error}"),
        };
        let room = Room::new(&world, &name, key, Budget::new(600, 600, 20));
        {
            let mut state = self.state();
            state.room = Some(room);
            state.claims.clear();
        }
        match node::connect(&self.shared, &world, &preset) {
            Ok(()) => "joining".to_owned(),
            Err(error) => {
                self.state().room = None;
                error
            }
        }
    }

    fn say(&mut self, text: String) -> bool {
        let mut state = self.state();
        let Some(room) = state.room.as_mut() else {
            return false;
        };
        let Some(bytes) = room.say(&text, node::now_ms()) else {
            return false;
        };
        let topic = wire::topic(&room.world, "chat");
        drop(state);
        node::send(&self.shared, topic, bytes);
        true
    }

    fn place(&mut self, x: f64, y: f64, z: f64, yaw: f64, anim: i64) -> bool {
        let pose = Pose {
            p: [x as f32, y as f32, z as f32],
            yaw: yaw as f32,
            anim: anim.clamp(0, 255) as u8,
        };
        let mut state = self.state();
        let Some(room) = state.room.as_mut() else {
            return false;
        };
        let Some(bytes) = room.movement(pose, node::now_ms()) else {
            return false;
        };
        let topic = wire::topic(&room.world, "move");
        drop(state);
        node::send(&self.shared, topic, bytes);
        true
    }

    fn leave(&mut self) -> bool {
        let mut state = self.state();
        let Some(mut room) = state.room.take() else {
            return false;
        };
        drop(state);
        let topic = wire::topic(&room.world, "move");
        node::send(&self.shared, topic, room.leave(node::now_ms()));
        true
    }

    fn snapshot(&mut self) -> String {
        let job = self
            .shared
            .job
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .json();
        let mut state = self.state();
        let claims = state.claims.clone();
        let link = state.link.clone();
        let sent = state.sent;
        let failed = state.failed;
        let room = state.room.as_mut().map(|room| {
            let now = node::now_ms();
            serde_json::json!({
                "me": room.me(),
                "world": room.world,
                "peers": room.peers(now),
                "chat": room.chat().collect::<Vec<_>>(),
            })
        });
        serde_json::json!({
            "link": link,
            "sent": sent,
            "failed": failed,
            "room": room,
            "claims": claims,
            "job": job,
        })
        .to_string()
    }

    fn load_hunt(&mut self, announcement: String, organiser: String) -> bool {
        let Some(hunt) = Hunt::open(announcement.as_bytes(), &organiser) else {
            return false;
        };
        let mut job = self.shared.job.lock().unwrap_or_else(|e| e.into_inner());
        let mut state = self.state();
        if state.hunt.as_ref() != Some(&hunt) {
            job.stop();
            job.done.clear();
            state.hunt = Some(hunt);
        }
        true
    }

    fn inspect(&mut self, item: String) -> String {
        let Some(hunt) = self.state().hunt.clone() else {
            return "no hunt loaded".to_owned();
        };
        let mut job = self.shared.job.lock().unwrap_or_else(|e| e.into_inner());
        if job.done.contains_key(&item) {
            return "done".to_owned();
        }
        if job.running.is_some() {
            return "busy".to_owned();
        }
        job.run += 1;
        let run = job.run;
        job.running = Some((item.clone(), 0, hunt.pow.steps));
        drop(job);
        let shared = Arc::clone(&self.shared);
        std::thread::spawn(move || {
            let start = hunt::item_hash(&hunt.world, &hunt.seed, &item);
            let result = hunt::work(start, &hunt.pow, |step| {
                let mut job = shared.job.lock().unwrap_or_else(|e| e.into_inner());
                if job.run != run {
                    return false;
                }
                if let Some(running) = job.running.as_mut() {
                    running.1 = step;
                }
                true
            });
            let mut job = shared.job.lock().unwrap_or_else(|e| e.into_inner());
            if job.run != run {
                return;
            }
            job.running = None;
            if let Some(result) = result {
                job.done.insert(item, result);
            }
        });
        "started".to_owned()
    }

    fn cancel(&mut self) -> bool {
        let mut job = self.shared.job.lock().unwrap_or_else(|e| e.into_inner());
        let running = job.running.is_some();
        job.stop();
        running
    }

    fn claim(&mut self, item: String) -> String {
        let job = self.shared.job.lock().unwrap_or_else(|e| e.into_inner());
        let Some(result) = job.done.get(&item).copied() else {
            return String::new();
        };
        drop(job);
        let state = self.state();
        let (Some(room), Some(hunt)) = (state.room.as_ref(), state.hunt.as_ref()) else {
            return String::new();
        };
        if room.world != hunt.world {
            return String::new();
        }
        let bytes = hunt::claim(&hunt.world, &room.key, &result);
        let topic = wire::topic(&hunt.world, "claims");
        drop(state);
        let text = String::from_utf8_lossy(&bytes).into_owned();
        node::send(&self.shared, topic, bytes);
        text
    }
}

#[no_mangle]
pub extern "Rust" fn logos_module_install() {
    install::<GlassworksNet>();
}
