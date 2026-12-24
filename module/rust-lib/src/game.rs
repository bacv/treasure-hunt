use std::io::{BufRead, BufReader, Write};
use std::net::{TcpListener, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::{Arc, Mutex};

pub struct Game {
    child: Child,
    pub status: Arc<Mutex<String>>,
}

fn executable(dir: &Path) -> PathBuf {
    if cfg!(target_os = "macos") {
        dir.join("Godot.app/Contents/MacOS/Godot")
    } else {
        dir.join("godot")
    }
}

fn token() -> std::io::Result<String> {
    let mut bytes = [0u8; 16];
    std::io::Read::read_exact(&mut std::fs::File::open("/dev/urandom")?, &mut bytes)?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

fn serve(stream: TcpStream, token: &str, status: &Mutex<String>) -> std::io::Result<()> {
    let mut out = stream.try_clone()?;
    let mut greeted = false;
    for line in BufReader::new(stream).lines() {
        let message: serde_json::Value = serde_json::from_str(&line?)?;
        if !greeted && message["token"] != token {
            break;
        }
        greeted = true;
        if message["t"] == "hello" {
            *status.lock().unwrap() = format!("running on {}", message["adapter"]);
            out.write_all(b"{\"t\":\"welcome\"}\n")?;
        }
    }
    Ok(())
}

impl Game {
    pub fn launch(module: &Path) -> std::io::Result<Self> {
        let dir = module.join("game");
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let port = listener.local_addr()?.port();
        let token = token()?;
        let mut command = Command::new(executable(&dir));
        command
            .arg("--main-pack")
            .arg(dir.join("game.pck"))
            .arg("--")
            .arg(format!("--port={port}"))
            .env("TREASURE_TOKEN", &token)
            .env_remove("LD_LIBRARY_PATH")
            .env_remove("LD_PRELOAD")
            .stdin(Stdio::null());
        if let Some(path) = std::env::var_os("GLASSWORKS_LIBRARY_PATH") {
            command.env("LD_LIBRARY_PATH", path);
        }
        let child = command.spawn()?;
        let status = Arc::new(Mutex::new("starting".to_owned()));
        let shared = Arc::clone(&status);
        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                if let Err(error) = serve(stream, &token, &shared) {
                    eprintln!("game link: {error}");
                }
            }
        });
        Ok(Self { child, status })
    }

    pub fn running(&mut self) -> bool {
        matches!(self.child.try_wait(), Ok(None))
    }
}

impl Drop for Game {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}
