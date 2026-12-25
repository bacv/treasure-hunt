use crate::{finalized, node};
use std::io::{Read, Write};
use std::net::TcpListener;
use std::time::Duration;

const LIB: &str = "1111111111111111111111111111111111111111111111111111111111111111";
const TIP: &str = "2222222222222222222222222222222222222222222222222222222222222222";

fn info() -> String {
    format!(
        r#"{{"cryptarchia_info":{{"lib":"{LIB}","lib_slot":10,"tip":"{TIP}","slot":40,"height":12,"state":"Online"}},"phase":"Following"}}"#
    )
}

fn serve(answer: impl Fn(&str) -> Option<String> + Send + 'static) -> String {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let url = format!("http://{}/", listener.local_addr().unwrap());
    std::thread::spawn(move || {
        let mut held = Vec::new();
        for stream in listener.incoming() {
            let mut stream = stream.unwrap();
            let mut request = [0u8; 4096];
            let n = stream.read(&mut request).unwrap_or(0);
            let line = String::from_utf8_lossy(&request[..n]).lines().next().unwrap_or_default().to_owned();
            println!("node asked: {line}");
            match answer(&line) {
                Some(body) => {
                    let head = format!(
                        "HTTP/1.1 200 OK\r\ncontent-type: application/json\r\ncontent-length: {}\r\nconnection: close\r\n\r\n",
                        body.len()
                    );
                    let _ = stream.write_all(format!("{head}{body}").as_bytes());
                }
                None => held.push(stream),
            }
        }
    });
    url
}

#[tokio::test]
async fn c1_a_node_that_says_slot_10_is_final_but_serves_no_block_is_not_taken_as_an_empty_chain() {
    let url = serve(|line| Some(if line.contains("info") { info() } else { "[]".to_owned() }));
    let mut inscriptions = 0;
    let next = finalized(&node(&url).unwrap(), 0, |_| inscriptions += 1).await;
    println!("finalized() returned {:?} after {inscriptions} inscriptions", next.as_ref().map_err(ToString::to_string));
    assert!(
        next.is_err(),
        "the last irreversible block is {LIB} at slot 10, the node served no block up to slot 10, and the judge moved on to slot 11 for good"
    );
}

#[tokio::test]
async fn c2_a_node_that_stops_answering_does_not_hang_the_judge() {
    let url = serve(|_| None);
    let node = node(&url).unwrap();
    let scan = tokio::time::timeout(Duration::from_secs(40), finalized(&node, 0, |_| {})).await;
    assert!(
        scan.is_ok(),
        "after 40 s the read of the chain had neither failed nor returned; judge.rs awaits it inside its only loop, so verdicts, saving and SIGTERM wait with it"
    );
}
