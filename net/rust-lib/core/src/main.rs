use ed25519_dalek::SigningKey;
use glassworks_net::hunt::{self, Hunt};
use glassworks_net::wire::{self, PowParams};
use std::io::Read;
use std::time::Instant;

type Failure = Box<dyn std::error::Error>;

const USAGE: &str = "usage:
  glassworks-cli pubkey <seed-hex>
  glassworks-cli work <world> <seed> <item> [mem-kib steps]
  glassworks-cli announce <organiser-seed-hex> <world> <seed> <treasure-item> <mem-kib> <steps> [hint]...
  glassworks-cli claim <player-seed-hex> <world> <seed> <item> <mem-kib> <steps>
  glassworks-cli judge <organiser-public-hex> <hunt-file>   (claim on stdin)";

fn key(hex_seed: &str) -> Result<SigningKey, Failure> {
    let seed: [u8; 32] = hex::decode(hex_seed)?
        .try_into()
        .map_err(|_| "a seed is 32 bytes")?;
    Ok(SigningKey::from_bytes(&seed))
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
            let hunt = Hunt {
                world: (*world).to_owned(),
                seed: (*seed).to_owned(),
                pow,
                treasure: wire::public_hex(&hunt::item_key(&result)),
                hints: hints.iter().map(|h| (*h).to_owned()).collect(),
            };
            println!("{}", String::from_utf8(hunt.seal(&key(organiser)?))?);
        }
        ["claim", player, world, seed, item, mem, steps] => {
            let result = solve(world, seed, item, &pow(mem, steps)?)?;
            println!(
                "{}",
                String::from_utf8(hunt::claim(world, &key(player)?, &result))?
            );
        }
        ["judge", organiser, file] => {
            let hunt = Hunt::open(std::fs::read_to_string(file)?.trim().as_bytes(), organiser)
                .ok_or("not a hunt signed by this organiser")?;
            let mut claim = String::new();
            std::io::stdin().read_to_string(&mut claim)?;
            let verdict = hunt
                .judge(claim.trim().as_bytes())
                .ok_or("not a valid claim for this hunt")?;
            println!(
                "{} player={}",
                if verdict.found {
                    "FOUND"
                } else {
                    "not the treasure"
                },
                verdict.player
            );
        }
        _ => return Err(USAGE.into()),
    }
    Ok(())
}
