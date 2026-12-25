use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const MAX_WIRE: usize = 4096;
const DOMAIN: &[u8] = b"glassworks/msg/v1";

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PowParams {
    pub mem_kib: u32,
    pub steps: u32,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Sample(pub f32, pub f32, pub f32, pub f32, pub u8, pub f32);

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "t", rename_all = "lowercase")]
pub enum Body {
    Hunt {
        world: String,
        seed: String,
        pow: PowParams,
        treasure: String,
        hints: Vec<String>,
    },
    Chat {
        world: String,
        name: String,
        seq: u64,
        text: String,
    },
    Move {
        world: String,
        name: String,
        seq: u64,
        path: Vec<Sample>,
        #[serde(default, skip_serializing_if = "String::is_empty")]
        extra: String,
        #[serde(default, skip_serializing_if = "Vec::is_empty")]
        times: Vec<u64>,
        #[serde(default, skip_serializing_if = "is_zero")]
        en: u64,
    },
    Leave {
        world: String,
        seq: u64,
    },
    Claim {
        world: String,
        key: String,
        proof: String,
    },
    Verdict {
        world: String,
        hunt: String,
        player: String,
        key: String,
        found: bool,
        place: u32,
        #[serde(default, skip_serializing_if = "String::is_empty")]
        salt: String,
    },
}

fn is_zero(n: &u64) -> bool {
    *n == 0
}

#[derive(Serialize, Deserialize)]
struct Envelope {
    b: String,
    k: String,
    s: String,
}

pub fn tagged(domain: &[u8], parts: &[&[u8]]) -> [u8; 32] {
    let mut hash = Sha256::new();
    for part in std::iter::once(&domain).chain(parts) {
        hash.update((part.len() as u64).to_le_bytes());
        hash.update(part);
    }
    hash.finalize().into()
}

pub fn public_hex(key: &SigningKey) -> String {
    hex::encode(key.verifying_key().as_bytes())
}

pub fn verify_hex(key: &str, message: &[u8], signature: &str) -> bool {
    let upper = |text: &str| text.bytes().any(|c| c.is_ascii_uppercase());
    if upper(key) || upper(signature) {
        return false;
    }
    let Ok(key) = hex::decode(key) else {
        return false;
    };
    let Ok(key) = <[u8; 32]>::try_from(key.as_slice()) else {
        return false;
    };
    let Ok(key) = VerifyingKey::from_bytes(&key) else {
        return false;
    };
    let Ok(signature) = hex::decode(signature) else {
        return false;
    };
    let Ok(signature) = Signature::from_slice(&signature) else {
        return false;
    };
    !key.is_weak() && key.verify(message, &signature).is_ok()
}

pub fn seal(key: &SigningKey, body: &Body) -> Vec<u8> {
    let b = serde_json::to_string(body).expect("a body always serializes");
    let s = hex::encode(key.sign(&tagged(DOMAIN, &[b.as_bytes()])).to_bytes());
    let envelope = Envelope {
        b,
        k: public_hex(key),
        s,
    };
    serde_json::to_vec(&envelope).expect("an envelope always serializes")
}

pub fn open(bytes: &[u8]) -> Option<(String, Body)> {
    if bytes.len() > MAX_WIRE {
        return None;
    }
    let envelope: Envelope = serde_json::from_slice(bytes).ok()?;
    let digest = tagged(DOMAIN, &[envelope.b.as_bytes()]);
    if !verify_hex(&envelope.k, &digest, &envelope.s) {
        return None;
    }
    let body = serde_json::from_str(&envelope.b).ok()?;
    Some((envelope.k, body))
}

pub fn is_compact(bytes: &[u8]) -> bool {
    let Ok(envelope) = serde_json::from_slice::<Envelope>(bytes) else {
        return false;
    };
    let body = serde_json::from_str::<Body>(&envelope.b)
        .ok()
        .and_then(|body| serde_json::to_string(&body).ok());
    body.as_ref() == Some(&envelope.b)
        && serde_json::to_vec(&envelope).is_ok_and(|same| same == bytes)
}

pub fn topic(world: &str, kind: &str) -> String {
    format!("/glassworks/1/{kind}-{world}/json")
}
