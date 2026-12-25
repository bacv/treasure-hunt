use crate::wire;
use blake2::digest::consts::U32;
use blake2::{Blake2b, Digest};
use ed25519_dalek::{Signer, SigningKey};
use serde_json::{json, Value};

const INSCRIBE: u64 = 0x11;
const TRANSFER: u64 = 0;
const PRIORITY_PERCENT: u64 = 12;

pub struct Post {
    key: SigningKey,
    op: Value,
    wallet: String,
}

fn bytes32(value: &Value) -> Option<[u8; 32]> {
    hex::decode(value.as_str()?).ok()?.try_into().ok()
}

fn count(items: &[Value]) -> Option<u8> {
    u8::try_from(items.len()).ok()
}

fn encode_op(op: &Value) -> Option<Vec<u8>> {
    let payload = &op["payload"];
    let mut out = Vec::new();
    match op["opcode"].as_u64()? {
        INSCRIBE => {
            let text = hex::decode(payload["inscription"].as_str()?).ok()?;
            out.push(INSCRIBE as u8);
            out.extend(bytes32(&payload["channel_id"])?);
            out.extend(u32::try_from(text.len()).ok()?.to_le_bytes());
            out.extend(text);
            out.extend(bytes32(&payload["parent"])?);
            out.extend(bytes32(&payload["signer"])?);
        }
        TRANSFER => {
            let (inputs, outputs) = (
                payload["inputs"].as_array()?,
                payload["outputs"].as_array()?,
            );
            out.push(TRANSFER as u8);
            out.push(count(inputs)?);
            for input in inputs {
                out.extend(bytes32(input)?);
            }
            out.push(count(outputs)?);
            for output in outputs {
                out.extend(output["value"].as_u64()?.to_le_bytes());
                out.extend(bytes32(&output["pk"])?);
            }
        }
        _ => return None,
    }
    Some(out)
}

pub fn message_id(op: &Value) -> Option<[u8; 32]> {
    let bytes = encode_op(op).filter(|_| op["opcode"] == INSCRIBE)?;
    Some(Blake2b::<U32>::digest(&bytes[1..]).into())
}

pub fn tx_hash(tx: &Value) -> Option<[u8; 32]> {
    let mut hasher = Blake2b::<U32>::new();
    hasher.update(b"MANTLE_TXHASH_V1");
    match tx.get("fork_digest") {
        None | Some(Value::Null) => {}
        Some(digest) => hasher.update(bytes32(digest)?),
    }
    let ops = tx["ops"].as_array()?;
    hasher.update([count(ops)?]);
    for op in ops {
        hasher.update(encode_op(op)?);
    }
    Some(hasher.finalize().into())
}

impl Post {
    pub fn new(claim: &[u8], seed: [u8; 32], wallet: &str) -> Self {
        let key = SigningKey::from_bytes(&seed);
        let channel = wire::tagged(b"glassworks/channel/v1", &[&seed]);
        let op = json!({"opcode": INSCRIBE, "payload": {
            "channel_id": hex::encode(channel),
            "inscription": hex::encode(claim),
            "parent": "00".repeat(32),
            "signer": wire::public_hex(&key),
        }});
        Self {
            key,
            op,
            wallet: wallet.to_owned(),
        }
    }

    pub fn channel(&self) -> &str {
        self.op["payload"]["channel_id"]
            .as_str()
            .unwrap_or_default()
    }

    pub fn fund_request(&self, max_fee: u64) -> Value {
        json!({
            "tip": null,
            "tx_builder": {
                "mantle_tx": {"ops": [self.op]},
                "ledger_inputs": [],
                "pending_transfer": {"inputs": [], "outputs": []},
                "channel_multi_sig_proofs": {},
            },
            "change_public_key": self.wallet,
            "funding_public_keys": [self.wallet],
            "max_tx_fee": max_fee,
            "priority_fee_percent": PRIORITY_PERCENT,
        })
    }

    pub fn sign(&self, funded: &Value) -> Result<Value, &'static str> {
        let tx = &funded["funded_tx"];
        let ops = tx["ops"].as_array().ok_or("no transaction in the reply")?;
        let [claim, fee] = ops.as_slice() else {
            return Err("the paid transaction has other operations");
        };
        if *claim != self.op {
            return Err("the paid transaction carries another claim");
        }
        let change = fee["payload"]["outputs"].as_array();
        if fee["opcode"] != TRANSFER
            || !change.is_some_and(|c| c.iter().all(|o| o["pk"] == self.wallet.as_str()))
        {
            return Err("the paid transaction sends money elsewhere");
        }
        if funded["transfer_proof"].is_null() {
            return Err("the wallet did not sign the fee");
        }
        let hash = tx_hash(tx).ok_or("the paid transaction has an unknown form")?;
        let signature = hex::encode(self.key.sign(&hash).to_bytes());
        Ok(json!({
            "mantle_tx": tx,
            "ops_proofs": [{"Ed25519Sig": signature}, funded["transfer_proof"]],
        }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const WALLET: &str = "0300000000000000000000000000000000000000000000000000000000000000";

    fn funded(post: &Post, to: &str) -> Value {
        json!({"funded_tx": {"ops": [post.op, {"opcode": 0, "payload": {
            "inputs": ["01".repeat(32)], "outputs": [{"value": 2, "pk": to}]}}]},
            "transfer_proof": {"ZkSig": {}}})
    }

    #[test]
    fn operations_are_encoded_like_in_the_node() {
        let inscribe = json!({"opcode": 17, "payload": {
            "channel_id": "20".repeat(32), "inscription": hex::encode("fixture"), "parent": "21".repeat(32),
            "signer": "a09aa5f47a6759802ff955f8dc2d2a14a5c99d23be97f864127ff9383455a4f0"}});
        let expected = format!(
            "11{}0700000066697874757265{}a09aa5f47a6759802ff955f8dc2d2a14a5c99d23be97f864127ff9383455a4f0",
            "20".repeat(32),
            "21".repeat(32)
        );
        assert_eq!(hex::encode(encode_op(&inscribe).unwrap()), expected);
        let one = format!("01{}", "00".repeat(31));
        let transfer = json!({"opcode": 0, "payload": {"inputs": [one], "outputs": [{"value": 2, "pk": WALLET}]}});
        assert_eq!(
            hex::encode(encode_op(&transfer).unwrap()),
            format!("0001{one}010200000000000000{WALLET}")
        );
    }

    #[test]
    fn only_the_own_claim_with_change_to_the_own_wallet_is_signed() {
        let post = Post::new(b"claim", [7; 32], WALLET);
        assert!(post.sign(&funded(&post, WALLET)).is_ok());
        assert!(post.sign(&funded(&post, &"04".repeat(32))).is_err());
        let other = Post::new(b"other", [7; 32], WALLET);
        assert!(post.sign(&funded(&other, WALLET)).is_err());
    }

    #[test]
    fn every_claim_gets_its_own_channel() {
        let (a, b) = (
            Post::new(b"claim", [7; 32], WALLET),
            Post::new(b"claim", [8; 32], WALLET),
        );
        assert_ne!(a.channel(), b.channel());
    }
}
