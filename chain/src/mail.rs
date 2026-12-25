use base64::Engine;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use serde_json::Value;
use std::process::Stdio;
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::Command;
use tokio::sync::mpsc::Sender;

const CALL_LIMIT: Duration = Duration::from_secs(30);
const PAUSE: Duration = Duration::from_secs(5);

pub enum Mail {
    Link(String),
    Message(Vec<u8>),
    Sent(usize, Result<String, String>),
    Lost(String),
}

#[derive(Clone)]
pub struct Delivery {
    pub command: Vec<String>,
    pub config: String,
}

impl Delivery {
    fn command(&self) -> Command {
        let mut command = Command::new(&self.command[0]);
        command
            .args(&self.command[1..])
            .stdin(Stdio::null())
            .kill_on_drop(true);
        command
    }

    async fn call(&self, args: &[&str]) -> Result<Value, String> {
        let mut command = self.command();
        command
            .args(["--json", "call", "delivery_module"])
            .args(args);
        let output = tokio::time::timeout(CALL_LIMIT, command.output())
            .await
            .map_err(|_| "logosctl did not answer".to_owned())?
            .map_err(|e| format!("cannot run logosctl: {e}"))?;
        let text = String::from_utf8_lossy(&output.stdout);
        let answer: Value = serde_json::from_str(text.trim())
            .map_err(|_| format!("unexpected answer from logosctl: {}", text.trim()))?;
        let result = &answer["result"];
        if result["success"] == true {
            return Ok(result["value"].clone());
        }
        let error = result["error"].as_str().or(answer["message"].as_str());
        Err(error.unwrap_or("refused").to_owned())
    }

    pub async fn send(&self, topic: &str, bytes: &[u8]) -> Result<String, String> {
        let text = std::str::from_utf8(bytes).map_err(|e| e.to_string())?;
        let hash = self.call(&["send", topic, text]).await?;
        Ok(hash.as_str().unwrap_or_default().to_owned())
    }

    async fn connect(&self, topic: &str) -> Result<(), String> {
        let status = self.call(&["getConnectionStatus"]).await;
        let mut started = Ok(Value::Null);
        if !matches!(status, Ok(state) if state != "Disconnected") {
            let _ = self.call(&["createNode", &self.config]).await;
            started = self.call(&["start"]).await;
        }
        match self.call(&["subscribe", topic]).await {
            Ok(_) => Ok(()),
            Err(error) => Err(format!("cannot listen: {error} (start: {started:?})")),
        }
    }

    async fn watch(&self, topic: &str, inbox: &Sender<Mail>) -> Result<(), String> {
        let load = ["--json", "module", "load", "delivery_module"];
        let _ = tokio::time::timeout(CALL_LIMIT * 2, self.command().args(load).output()).await;
        let mut watch = self
            .command()
            .args(["--json", "watch", "delivery_module"])
            .stdout(Stdio::piped())
            .spawn()
            .map_err(|e| format!("cannot run logosctl: {e}"))?;
        let output = watch.stdout.take().ok_or("logosctl has no output")?;
        let mut lines = BufReader::new(output).lines();
        let connect = async {
            loop {
                match self.connect(topic).await {
                    Ok(()) => {
                        let _ = inbox.send(Mail::Link("listening".to_owned())).await;
                        return std::future::pending::<()>().await;
                    }
                    Err(error) => {
                        let _ = inbox.send(Mail::Link(error)).await;
                        tokio::time::sleep(PAUSE).await;
                    }
                }
            }
        };
        let read = async {
            while let Ok(Some(line)) = lines.next_line().await {
                if let Some(mail) = parse(&line, topic)
                    && inbox.send(mail).await.is_err()
                {
                    break;
                }
            }
            "logosctl stopped watching".to_owned()
        };
        tokio::select! {
            () = connect => Ok(()),
            why = read => Err(why),
        }
    }

    pub async fn listen(self, topic: String, inbox: Sender<Mail>) {
        while !inbox.is_closed() {
            if let Err(error) = self.watch(&topic, &inbox).await {
                let _ = inbox.send(Mail::Link(error)).await;
            }
            tokio::time::sleep(PAUSE).await;
        }
    }
}

fn parse(line: &str, topic: &str) -> Option<Mail> {
    let event: Value = serde_json::from_str(line).ok()?;
    let data = &event["data"];
    match event["event"].as_str()? {
        "messageReceived" if data["arg1"] == topic => {
            let payload = data["arg2"]["_bytes"].as_str()?;
            Some(Mail::Message(URL_SAFE_NO_PAD.decode(payload).ok()?))
        }
        "connectionStateChanged" => Some(Mail::Link(data["arg0"].as_str()?.to_owned())),
        "messageError" if data["arg1"] == "NotPropagated" => {
            Some(Mail::Lost(data["arg0"].as_str()?.to_owned()))
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn events_are_read_as_logosctl_prints_them() {
        let line = r#"{"data":{"arg0":"0x9b","arg1":"/t","arg2":{"_bytes":"Pz8_Pj4-fn5-w7_Dv8O_"},"arg3":"live","arg4":1},"event":"messageReceived","module":"delivery_module","timestamp":"2026-12-25T01:17:42Z"}"#;
        let Some(Mail::Message(bytes)) = parse(line, "/t") else {
            panic!("no message");
        };
        assert_eq!(bytes, "???>>>~~~ÿÿÿ".as_bytes());
        assert!(parse(line, "/other").is_none());
        assert!(parse("not json", "/t").is_none());
    }

    #[test]
    fn only_a_message_no_peer_took_is_lost() {
        let line = |kind: &str| {
            format!(
                r#"{{"data":{{"arg0":"0x1","arg1":"{kind}","arg2":"","arg3":1}},"event":"messageError"}}"#
            )
        };
        assert!(
            matches!(parse(&line("NotPropagated"), "/t"), Some(Mail::Lost(hash)) if hash == "0x1")
        );
        assert!(parse(&line("NotStored"), "/t").is_none());
    }
}
