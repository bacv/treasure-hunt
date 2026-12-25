mod chain;
mod node;

use glassworks_net::game::Game;
use glassworks_net::lan;
use glassworks_net::session::{self, Session};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::mpsc::channel;
use std::sync::Arc;

pub trait TreasureHuntModule: Send + 'static {
    fn launch(&mut self) -> String;
    fn status(&mut self) -> String;
    fn quit(&mut self) -> bool;
    fn on_context_ready(&mut self, _context: &RustModuleContext) {}
}

include!(concat!(
    env!("CARGO_MANIFEST_DIR"),
    "/generated/provider_gen.rs"
));

#[derive(Default)]
struct TreasureHunt {
    session: Option<Arc<Session>>,
    game: Option<Game>,
}

fn engine(dir: &Path) -> PathBuf {
    if cfg!(target_os = "macos") {
        dir.join("Godot.app/Contents/MacOS/Godot")
    } else {
        dir.join("godot")
    }
}

fn command(dir: &Path) -> Command {
    let mut command = Command::new(engine(dir));
    command
        .arg("--main-pack")
        .arg(dir.join("game.pck"))
        .env_remove("LD_LIBRARY_PATH")
        .env_remove("LD_PRELOAD")
        .env("GLASSWORKS_MOUTH", dir.join("voice"));
    if let Some(path) = std::env::var_os("GLASSWORKS_LIBRARY_PATH") {
        command.env("LD_LIBRARY_PATH", path);
    }
    command.arg("--");
    if let Ok(extra) = std::env::var("GLASSWORKS_GAME_ARGS") {
        command.args(extra.split_whitespace());
    }
    command
}

impl TreasureHunt {
    fn session(&mut self) -> Result<Arc<Session>, String> {
        if let Some(session) = &self.session {
            return Ok(Arc::clone(session));
        }
        let context = context().ok_or("the module has no context yet")?;
        let file = Path::new(&context.module_path).join("game/hunt.json");
        let text = std::fs::read_to_string(&file).map_err(|e| format!("{}: {e}", file.display()))?;
        let (hunt, organiser) =
            session::open_hunt(&text).ok_or("the hunt is not signed by its organiser")?;
        let (network, packets) = channel();
        let store = Path::new(&context.instance_persistence_path);
        let session = Session::start(hunt, organiser, "Explorer", store, network)
            .map_err(|e| format!("cannot open the save folder: {e}"))?;
        session
            .pay_with(chain::caller())
            .map_err(|e| format!("cannot read the payments: {e}"))?;
        if let Some(Err(error)) = lan::Config::from_env().map(|config| session.nearby(config)) {
            eprintln!("treasure_hunt: no local network path: {error}");
        }
        if let Err(error) = node::connect(&session, packets) {
            session.link(&format!("offline: {error}"));
        }
        self.session = Some(Arc::clone(&session));
        Ok(session)
    }

    fn try_launch(&mut self) -> Result<&'static str, String> {
        if self.game.as_mut().is_some_and(|game| game.exit().is_none()) {
            return Ok("already running");
        }
        let session = self.session()?;
        let context = context().ok_or("the module has no context yet")?;
        let dir = Path::new(&context.module_path).join("game");
        self.game = Some(
            Game::launch(command(&dir), session)
                .map_err(|e| format!("cannot start the game: {e}"))?,
        );
        Ok("started")
    }
}

impl TreasureHuntModule for TreasureHunt {
    fn launch(&mut self) -> String {
        match self.try_launch() {
            Ok(state) => state.to_owned(),
            Err(error) => error,
        }
    }

    fn status(&mut self) -> String {
        let game = match self.game.as_mut() {
            None => "not started".to_owned(),
            Some(game) => match (game.exit(), game.adapter()) {
                (Some(_), _) => "closed".to_owned(),
                (None, Some(adapter)) => format!("running on {adapter}"),
                (None, None) => "starting".to_owned(),
            },
        };
        let hunt = self.session.as_ref().map(|s| s.summary());
        serde_json::json!({"game": game, "hunt": hunt}).to_string()
    }

    fn quit(&mut self) -> bool {
        self.game.take().is_some()
    }
}

#[no_mangle]
pub extern "Rust" fn logos_module_install() {
    install::<TreasureHunt>();
}
