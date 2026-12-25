use crate::wire::{self, Body, PowParams};
use argon2::{Algorithm, Argon2, Block, Params, Version};
use ed25519_dalek::{Signer, SigningKey};
use serde::{Deserialize, Serialize};

pub const DEFAULT_POW: PowParams = PowParams {
    mem_kib: 32 * 1024,
    steps: 400,
};

#[derive(Debug, Clone, PartialEq)]
pub struct Hunt {
    pub world: String,
    pub seed: String,
    pub pow: PowParams,
    pub treasure: String,
    pub hints: Vec<String>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct Claim {
    pub player: String,
    pub key: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Answer {
    pub salt: String,
    pub key: String,
}

impl Answer {
    pub fn commitment(&self) -> String {
        hex::encode(wire::tagged(
            b"glassworks/treasure/v2",
            &[self.salt.as_bytes(), self.key.as_bytes()],
        ))
    }

    pub fn fits(&self, hunt: &Hunt) -> bool {
        self.salt.len() >= 32 && self.commitment() == hunt.treasure
    }

    pub fn wins(&self, claim: &Claim) -> bool {
        self.key == claim.key
    }
}

pub fn item_hash(world: &str, seed: &str, item: &str) -> [u8; 32] {
    wire::tagged(
        b"glassworks/item/v1",
        &[world.as_bytes(), seed.as_bytes(), item.as_bytes()],
    )
}

pub fn work(
    start: [u8; 32],
    pow: &PowParams,
    mut progress: impl FnMut(u32) -> bool,
) -> Option<[u8; 32]> {
    let params = Params::new(pow.mem_kib, 1, 1, Some(32)).ok()?;
    let mut memory = vec![Block::default(); params.block_count()];
    let argon = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    let mut state = start;
    for step in 0..pow.steps {
        let salt = wire::tagged(b"glassworks/pow/v1", &[&step.to_le_bytes()]);
        let mut next = [0u8; 32];
        argon
            .hash_password_into_with_memory(&state, &salt, &mut next, &mut memory)
            .ok()?;
        state = next;
        if !progress(step + 1) {
            return None;
        }
    }
    Some(state)
}

pub fn item_key(result: &[u8; 32]) -> SigningKey {
    SigningKey::from_bytes(&wire::tagged(b"glassworks/key/v1", &[result]))
}

impl Hunt {
    fn claim_message(&self, player: &str) -> [u8; 32] {
        wire::tagged(
            b"glassworks/claim/v2",
            &[
                self.world.as_bytes(),
                self.treasure.as_bytes(),
                player.as_bytes(),
            ],
        )
    }

    pub fn claim(&self, player: &SigningKey, result: &[u8; 32]) -> Vec<u8> {
        let key = item_key(result);
        let message = self.claim_message(&wire::public_hex(player));
        let body = Body::Claim {
            world: self.world.clone(),
            key: wire::public_hex(&key),
            proof: hex::encode(key.sign(&message).to_bytes()),
        };
        wire::seal(player, &body)
    }

    pub fn open(bytes: &[u8], organiser: &str) -> Option<Self> {
        let (signer, body) = wire::open(bytes)?;
        if signer != organiser {
            return None;
        }
        match body {
            Body::Hunt {
                world,
                seed,
                pow,
                treasure,
                hints,
            } => Some(Self {
                world,
                seed,
                pow,
                treasure,
                hints,
            }),
            _ => None,
        }
    }

    pub fn seal(&self, organiser: &SigningKey) -> Vec<u8> {
        wire::seal(
            organiser,
            &Body::Hunt {
                world: self.world.clone(),
                seed: self.seed.clone(),
                pow: self.pow.clone(),
                treasure: self.treasure.clone(),
                hints: self.hints.clone(),
            },
        )
    }

    pub fn judge(&self, bytes: &[u8]) -> Option<Claim> {
        let (player, body) = wire::open(bytes)?;
        let Body::Claim { world, key, proof } = body else {
            return None;
        };
        if world != self.world
            || !wire::is_compact(bytes)
            || !wire::verify_hex(&key, &self.claim_message(&player), &proof)
        {
            return None;
        }
        Some(Claim { player, key })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const FAST: PowParams = PowParams {
        mem_kib: 64,
        steps: 4,
    };

    fn solve(item: &str) -> [u8; 32] {
        work(item_hash("w", "s", item), &FAST, |_| true).unwrap()
    }

    fn answer() -> Answer {
        Answer {
            salt: "5a".repeat(32),
            key: wire::public_hex(&item_key(&solve("vase"))),
        }
    }

    fn hunt() -> Hunt {
        Hunt {
            world: "w".into(),
            seed: "s".into(),
            pow: FAST,
            treasure: answer().commitment(),
            hints: vec!["under glass".into()],
        }
    }

    fn player(n: u8) -> SigningKey {
        SigningKey::from_bytes(&[n; 32])
    }

    #[test]
    fn work_is_deterministic_and_known() {
        assert_eq!(solve("vase"), solve("vase"));
        assert_ne!(solve("vase"), solve("crate"));
        assert_eq!(
            hex::encode(item_hash("w", "s", "vase")),
            hex::encode(item_hash("w", "s", "vase"))
        );
    }

    #[test]
    fn work_reports_every_step_and_stops_on_cancel() {
        let mut seen = Vec::new();
        work([0; 32], &FAST, |step| {
            seen.push(step);
            true
        });
        assert_eq!(seen, [1, 2, 3, 4]);
        assert_eq!(work([0; 32], &FAST, |step| step < 2), None);
    }

    #[test]
    fn only_the_treasure_wins() {
        let hunt = hunt();
        let right = hunt.claim(&player(1), &solve("vase"));
        let wrong = hunt.claim(&player(1), &solve("crate"));
        assert!(answer().fits(&hunt));
        assert!(answer().wins(&hunt.judge(&right).unwrap()));
        assert!(!answer().wins(&hunt.judge(&wrong).unwrap()));
    }

    #[test]
    fn the_hunt_and_the_work_together_do_not_show_the_treasure() {
        let hunt = hunt();
        let key = wire::public_hex(&item_key(&solve("vase")));
        assert!(!String::from_utf8(hunt.seal(&player(9)))
            .unwrap()
            .contains(&key));
        let guess = Answer {
            salt: String::new(),
            key,
        };
        assert!(!guess.fits(&hunt));
    }

    #[test]
    fn a_copied_proof_cannot_be_claimed_by_someone_else() {
        let hunt = hunt();
        let (_, body) = wire::open(&hunt.claim(&player(1), &solve("vase"))).unwrap();
        assert_eq!(hunt.judge(&wire::seal(&player(2), &body)), None);
    }

    #[test]
    fn a_claim_never_contains_the_work_result() {
        let result = solve("vase");
        let sealed = String::from_utf8(hunt().claim(&player(1), &result)).unwrap();
        assert!(!sealed.contains(&hex::encode(result)));
        assert!(!sealed.contains(&hex::encode(item_key(&result).to_bytes())));
    }

    #[test]
    fn a_claim_counts_only_in_the_hunt_it_was_made_for() {
        let other = Hunt {
            treasure: "00".repeat(32),
            ..hunt()
        };
        let claim = hunt().claim(&player(1), &solve("vase"));
        assert!(hunt().judge(&claim).is_some());
        assert_eq!(other.judge(&claim), None);
    }

    #[test]
    fn hunt_needs_the_organiser_and_rejects_tampering() {
        let organiser = player(9);
        let bytes = hunt().seal(&organiser);
        let key = wire::public_hex(&organiser);
        assert_eq!(Hunt::open(&bytes, &key), Some(hunt()));
        assert_eq!(Hunt::open(&bytes, &wire::public_hex(&player(8))), None);
        let tampered = String::from_utf8(bytes).unwrap().replace("glass", "grass");
        assert_eq!(Hunt::open(tampered.as_bytes(), &key), None);
    }
}
