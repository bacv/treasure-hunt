mod game;

pub trait TreasureHuntModule: Send + 'static {
    fn launch(&mut self) -> String;
    fn status(&mut self) -> String;
    fn quit(&mut self) -> bool;
    fn on_context_ready(&mut self, _context: &RustModuleContext) {}
}

include!(concat!(env!("CARGO_MANIFEST_DIR"), "/generated/provider_gen.rs"));

#[derive(Default)]
struct TreasureHunt {
    game: Option<game::Game>,
}

impl TreasureHuntModule for TreasureHunt {
    fn launch(&mut self) -> String {
        if self.game.as_mut().is_some_and(game::Game::running) {
            return "already running".to_owned();
        }
        let Some(context) = context() else {
            return "the module has no context yet".to_owned();
        };
        match game::Game::launch(std::path::Path::new(&context.module_path)) {
            Ok(game) => {
                self.game = Some(game);
                "started".to_owned()
            }
            Err(error) => format!("cannot start the game: {error}"),
        }
    }

    fn status(&mut self) -> String {
        let Some(game) = self.game.as_mut() else {
            return "not started".to_owned();
        };
        if game.running() {
            game.status.lock().unwrap().clone()
        } else {
            "closed".to_owned()
        }
    }

    fn quit(&mut self) -> bool {
        self.game.take().is_some()
    }
}

#[no_mangle]
pub extern "Rust" fn logos_module_install() {
    install::<TreasureHunt>();
}
