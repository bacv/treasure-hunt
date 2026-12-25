use ed25519_dalek::SigningKey;
use glassworks_net::hunt::{self, Answer, Hunt};
use glassworks_net::post::Post;
use glassworks_net::wire::{self, PowParams};
use std::io::Read;
use std::time::Instant;

type Failure = Box<dyn std::error::Error>;

const USAGE: &str = "usage:
  glassworks-cli pubkey <seed-hex>
  glassworks-cli work <world> <seed> <item> [mem-kib steps]
  glassworks-cli announce <organiser-seed-hex> <world> <seed> <treasure-item> <mem-kib> <steps> [hint]...   (prints the announcement, then the secret answer)
  glassworks-cli claim <player-seed-hex> <world> <seed> <treasure> <item> <mem-kib> <steps>
  glassworks-cli judge <organiser-public-hex> <hunt-file> <answer-file>   (claim on stdin)
  glassworks-cli fund <channel-seed-hex> <wallet-public-hex> <claim-file> <max-fee>   (prints the request for wallet_fund_tx)
  glassworks-cli sign <channel-seed-hex> <wallet-public-hex> <claim-file>   (reply of wallet_fund_tx on stdin, prints the transaction)
  glassworks-cli near <hunt-file> <store-dir> <name> <seconds> <per-second> <feed-ms>   (walks in a circle and measures what arrives over the local network)";

fn key(hex_seed: &str) -> Result<SigningKey, Failure> {
    let seed: [u8; 32] = hex::decode(hex_seed)?
        .try_into()
        .map_err(|_| "a seed is 32 bytes")?;
    Ok(SigningKey::from_bytes(&seed))
}

fn claim_text(path: &str) -> Result<String, Failure> {
    Ok(std::fs::read_to_string(path)?.trim().to_owned())
}

fn solve(world: &str, seed: &str, item: &str, pow: &PowParams) -> Result<[u8; 32], Failure> {
    hunt::work(hunt::item_hash(world, seed, item), pow, |_| true)
        .ok_or_else(|| "bad work parameters".into())
}

fn pow(mem: &str, steps: &str) -> Result<PowParams, Failure> {
    Ok(PowParams {
        mem_kib: mem.parse()?,
        steps: steps.parse()?,
    })
}

fn near(
    file: &str,
    store: &str,
    name: &str,
    seconds: u64,
    rate: u64,
    feed: u64,
) -> Result<(), Failure> {
    use glassworks_net::session::{self, Session};
    let (hunt, organiser) = session::open_hunt(&std::fs::read_to_string(file)?)
        .ok_or("the hunt file is not signed by its organiser")?;
    let (network, _unsent) = std::sync::mpsc::channel();
    let session = Session::start(hunt, organiser, name, store.as_ref(), network)?;
    let config = glassworks_net::lan::Config::from_env().ok_or("GLASSWORKS_LAN is off")?;
    session.nearby(config)?;
    let (game, heard) = std::sync::mpsc::channel();
    session.attach(game);
    let start = Instant::now();
    let listener = std::thread::spawn(move || {
        let (mut lags, mut gaps, mut last, mut first) = (Vec::new(), Vec::new(), None, None);
        for message in heard {
            if message["t"] != "peer" {
                continue;
            }
            let now = session::now_ms();
            first.get_or_insert(start.elapsed().as_millis());
            for time in message["times"].as_array().into_iter().flatten() {
                let time = time.as_u64().unwrap_or(now);
                lags.push(now.saturating_sub(time));
                gaps.extend(last.replace(time).map(|before| time.saturating_sub(before)));
            }
        }
        (lags, gaps, first)
    });
    let mut sent = 0u64;
    while start.elapsed().as_secs() < seconds {
        let turn = start.elapsed().as_secs_f32();
        let at = serde_json::json!([8.0 * turn.cos(), 0.1, 8.0 * turn.sin(), turn % 3.0, 0, 2.5]);
        let stone = sent
            .is_multiple_of(rate.max(1))
            .then(|| serde_json::json!({"k": "stone", "n": sent}));
        let extra: Vec<_> = stone.into_iter().collect();
        session.from_game(&serde_json::json!({"t": "pos", "at": at, "feed": feed, "extra": extra}));
        sent += 1;
        std::thread::sleep(std::time::Duration::from_micros(1_000_000 / rate.max(1)));
    }
    session.detach();
    let (mut lags, mut gaps, first) = listener.join().map_err(|_| "the listener failed")?;
    lags.sort_unstable();
    gaps.sort_unstable();
    let at = |list: &[u64], share: usize| list.get(list.len() * share / 100).copied().unwrap_or(0);
    println!(
        "{name}: sent {sent}, shown {} in {seconds} s, first after {} ms, lag ms median {} p95 {} worst {}, gap ms median {} p95 {} worst {}, {}",
        lags.len(),
        first.unwrap_or(0),
        at(&lags, 50),
        at(&lags, 95),
        lags.last().copied().unwrap_or(0),
        at(&gaps, 50),
        at(&gaps, 95),
        gaps.last().copied().unwrap_or(0),
        session.summary()
    );
    session.close();
    Ok(())
}

fn main() -> Result<(), Failure> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let args: Vec<&str> = args.iter().map(String::as_str).collect();
    match args.as_slice() {
        ["pubkey", seed] => println!("{}", wire::public_hex(&key(seed)?)),
        ["work", world, seed, item, rest @ ..] => {
            let pow = match rest {
                [mem, steps] => pow(mem, steps)?,
                _ => hunt::DEFAULT_POW,
            };
            let start = Instant::now();
            let result = solve(world, seed, item, &pow)?;
            println!(
                "{} {:.2}s",
                wire::public_hex(&hunt::item_key(&result)),
                start.elapsed().as_secs_f64()
            );
        }
        ["announce", organiser, world, seed, item, mem, steps, hints @ ..] => {
            let pow = pow(mem, steps)?;
            let result = solve(world, seed, item, &pow)?;
            let mut salt = [0u8; 32];
            std::fs::File::open("/dev/urandom")?.read_exact(&mut salt)?;
            let answer = Answer {
                salt: hex::encode(salt),
                key: wire::public_hex(&hunt::item_key(&result)),
            };
            let hunt = Hunt {
                world: (*world).to_owned(),
                seed: (*seed).to_owned(),
                pow,
                treasure: answer.commitment(),
                hints: hints.iter().map(|h| (*h).to_owned()).collect(),
            };
            println!("{}", String::from_utf8(hunt.seal(&key(organiser)?))?);
            println!("{}", serde_json::to_string(&answer)?);
        }
        ["claim", player, world, seed, treasure, item, mem, steps] => {
            let pow = pow(mem, steps)?;
            let result = solve(world, seed, item, &pow)?;
            let hunt = Hunt {
                world: (*world).to_owned(),
                seed: (*seed).to_owned(),
                pow,
                treasure: (*treasure).to_owned(),
                hints: Vec::new(),
            };
            println!("{}", String::from_utf8(hunt.claim(&key(player)?, &result))?);
        }
        ["judge", organiser, file, secret] => {
            let answer: Answer = serde_json::from_str(&std::fs::read_to_string(secret)?)?;
            let hunt = Hunt::open(std::fs::read_to_string(file)?.trim().as_bytes(), organiser)
                .ok_or("not a hunt signed by this organiser")?;
            if !answer.fits(&hunt) {
                return Err("this answer does not belong to this hunt".into());
            }
            let mut claim = String::new();
            std::io::stdin().read_to_string(&mut claim)?;
            let verdict = hunt
                .judge(claim.trim().as_bytes())
                .ok_or("not a valid claim for this hunt")?;
            println!(
                "{} player={}",
                if answer.wins(&verdict) {
                    "FOUND"
                } else {
                    "not the treasure"
                },
                verdict.player
            );
        }
        ["fund", seed, wallet, claim, max] => {
            let post = Post::new(claim_text(claim)?.as_bytes(), key(seed)?.to_bytes(), wallet);
            eprintln!("channel {}", post.channel());
            println!("{}", post.fund_request(max.parse()?));
        }
        ["sign", seed, wallet, claim] => {
            let post = Post::new(claim_text(claim)?.as_bytes(), key(seed)?.to_bytes(), wallet);
            let funded = serde_json::from_reader(std::io::stdin())?;
            println!("{}", post.sign(&funded)?);
        }
        ["near", file, store, name, seconds, rate, feed] => {
            near(
                file,
                store,
                name,
                seconds.parse()?,
                rate.parse()?,
                feed.parse()?,
            )?;
        }
        _ => return Err(USAGE.into()),
    }
    Ok(())
}
