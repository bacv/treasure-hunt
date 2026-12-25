use crate::session::Session;
use serde_json::Value;
use std::io::{BufRead, BufReader, Read, Write};
use std::net::{Shutdown, TcpListener, TcpStream};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::channel;
use std::sync::{Arc, Mutex};
use std::time::Duration;

const LINE: u64 = 64 * 1024;

const FAREWELL: Duration = Duration::from_secs(5);

pub struct Game {
    child: Arc<Mutex<Child>>,
    stream: Arc<Mutex<Option<TcpStream>>>,
    adapter: Arc<Mutex<Option<String>>>,
}

fn token() -> std::io::Result<String> {
    let mut bytes = [0u8; 16];
    std::fs::File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(hex::encode(bytes))
}

fn next(reader: &mut impl BufRead) -> Option<Value> {
    let mut line = Vec::new();
    let read = reader.take(LINE).read_until(b'\n', &mut line).ok()?;
    if read == 0 || line.last() != Some(&b'\n') {
        return None;
    }
    serde_json::from_slice(&line).ok()
}

fn serve(
    stream: &TcpStream,
    token: &str,
    session: &Arc<Session>,
    adapter: &Mutex<Option<String>>,
) -> std::io::Result<bool> {
    let mut reader = BufReader::new(stream.try_clone()?);
    let Some(hello) = next(&mut reader) else {
        return Ok(false);
    };
    if hello["t"] != "hello" || hello["token"] != token {
        return Ok(false);
    }
    *adapter.lock().unwrap() = Some(hello["adapter"].as_str().unwrap_or("?").to_owned());
    stream.set_nodelay(true)?;
    let (sender, messages) = channel::<Value>();
    let mut out = stream.try_clone()?;
    std::thread::spawn(move || {
        for message in messages {
            if out.write_all(format!("{message}\n").as_bytes()).is_err() {
                break;
            }
        }
    });
    session.attach(sender);
    while let Some(message) = next(&mut reader) {
        session.from_game(&message);
    }
    session.detach();
    Ok(true)
}

fn ended(child: &Mutex<Child>) -> Option<bool> {
    let status = child.lock().unwrap().try_wait().ok().flatten();
    status.map(|s| s.success())
}

fn finish(child: &Mutex<Child>, patience: Duration) {
    let end = std::time::Instant::now() + patience;
    while std::time::Instant::now() < end {
        if ended(child).is_some() {
            return;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    let mut child = child.lock().unwrap();
    let _ = child.kill();
    let _ = child.wait();
}

impl Game {
    pub fn launch(mut command: Command, session: Arc<Session>) -> std::io::Result<Self> {
        let listener = TcpListener::bind("127.0.0.1:0")?;
        let port = listener.local_addr()?.port();
        let token = token()?;
        let child = command
            .arg(format!("--port={port}"))
            .env("TREASURE_TOKEN", &token)
            .stdin(Stdio::null())
            .spawn()?;
        let child = Arc::new(Mutex::new(child));
        let process = Arc::clone(&child);
        let held = Arc::new(Mutex::new(None));
        let adapter = Arc::new(Mutex::new(None));
        let (keep, seen) = (Arc::clone(&held), Arc::clone(&adapter));
        std::thread::spawn(move || {
            for stream in listener.incoming().flatten() {
                *keep.lock().unwrap() = stream.try_clone().ok();
                match serve(&stream, &token, &session, &seen) {
                    Ok(true) => {
                        finish(&process, FAREWELL);
                        break;
                    }
                    Ok(false) => {}
                    Err(error) => eprintln!("game link: {error}"),
                }
                let _ = stream.shutdown(Shutdown::Both);
            }
        });
        Ok(Self {
            child,
            stream: held,
            adapter,
        })
    }

    pub fn adapter(&self) -> Option<String> {
        self.adapter.lock().unwrap().clone()
    }

    pub fn exit(&mut self) -> Option<bool> {
        ended(&self.child)
    }
}

impl Drop for Game {
    fn drop(&mut self) {
        if let Some(stream) = self.stream.lock().unwrap().take() {
            let _ = stream.shutdown(Shutdown::Both);
        }
        finish(&self.child, Duration::from_secs(3));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_process_that_does_not_end_is_killed() {
        let stuck = Mutex::new(Command::new("sleep").arg("60").spawn().unwrap());
        let begun = std::time::Instant::now();
        finish(&stuck, Duration::from_millis(300));
        assert_eq!(ended(&stuck), Some(false));
        assert!(begun.elapsed() < Duration::from_secs(5));
    }
}
