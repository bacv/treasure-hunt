use crate::room::NAME_MAX_CHARS;
use crate::wire::{self, Sample};
use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket};

pub const PORT: u16 = 47_806;
pub const PORTS: u16 = 8;
pub const GROUP: Ipv4Addr = Ipv4Addr::new(239, 255, 71, 87);
pub const DATAGRAM_MAX: usize = 1200;
pub const LIVE_MS: u64 = 3_000;
pub const MATES_MAX: usize = 64;
const MAGIC: &[u8; 4] = b"GWL1";
const DOMAIN: &[u8] = b"glassworks/lan/v1";
const TAG: &[u8] = b"glassworks/lan/world/v1";
const ASK: &[u8] = b"glassworks/lan/ask/v1";
const HEAD: usize = 4 + 8 + 32 + 64;
const HELLO_MS: u64 = 2_000;
const EAGER_MS: u64 = 400;
const EAGER: u32 = 5;
const GREET_MS: u64 = 1_000;
const FORGET_MS: u64 = 30_000;
const GATE_PER_S: f64 = 80.0;
const GATE_BURST: f64 = 160.0;
const GATES_MAX: usize = 256;
const ALL_PER_S: f64 = 2_000.0;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "t", rename_all = "lowercase")]
pub enum Frame {
    Hello {
        sid: u64,
    },
    Greet {
        sid: u64,
        ask: u64,
        echo: u64,
        seq: u64,
    },
    Pos {
        sid: u64,
        seq: u64,
        time: u64,
        at: Sample,
        name: String,
        #[serde(default, skip_serializing_if = "Vec::is_empty")]
        extra: Vec<(u64, Value)>,
    },
    Bye {
        sid: u64,
        seq: u64,
    },
}

#[derive(Debug, PartialEq)]
pub enum Event {
    Pos {
        id: String,
        name: String,
        seq: u64,
        time: u64,
        at: Sample,
        extra: Vec<(u64, Value)>,
    },
    Bye {
        id: String,
        seq: u64,
    },
}

#[derive(Debug, Clone)]
pub struct Config {
    pub bind: SocketAddr,
    pub span: u16,
    pub hello: Vec<Ipv4Addr>,
    pub loopback: bool,
}

impl Config {
    pub fn lan() -> Self {
        Self {
            bind: (Ipv4Addr::UNSPECIFIED, PORT).into(),
            span: PORTS,
            hello: vec![GROUP, Ipv4Addr::BROADCAST],
            loopback: false,
        }
    }

    pub fn loopback() -> Self {
        Self {
            bind: (Ipv4Addr::LOCALHOST, PORT).into(),
            span: PORTS,
            hello: vec![Ipv4Addr::LOCALHOST],
            loopback: true,
        }
    }

    pub fn from_env() -> Option<Self> {
        match std::env::var("GLASSWORKS_LAN").as_deref() {
            Ok("off") => None,
            Ok("loopback") => Some(Self::loopback()),
            _ => Some(Self::lan()),
        }
    }

    pub fn ports(&self) -> impl Iterator<Item = u16> {
        let first = self.bind.port();
        (0..self.span).map(move |n| first.wrapping_add(n))
    }
}

pub fn near(ip: IpAddr, loopback: bool) -> bool {
    match ip {
        IpAddr::V4(ip) => ip.is_private() || ip.is_link_local() || loopback && ip.is_loopback(),
        IpAddr::V6(_) => false,
    }
}

pub fn open(config: &Config) -> std::io::Result<UdpSocket> {
    let ip = config.bind.ip();
    let taken = config
        .ports()
        .find_map(|port| UdpSocket::bind((ip, port)).ok());
    let socket = taken.map_or_else(|| UdpSocket::bind((ip, 0)), Ok)?;
    socket.set_ttl(1)?;
    socket.set_multicast_ttl_v4(1)?;
    socket.set_broadcast(true)?;
    socket.set_read_timeout(Some(std::time::Duration::from_millis(100)))?;
    Ok(socket)
}

pub fn listen(socket: &UdpSocket, on: bool) {
    let _ = if on {
        socket.join_multicast_v4(&GROUP, &Ipv4Addr::UNSPECIFIED)
    } else {
        socket.leave_multicast_v4(&GROUP, &Ipv4Addr::UNSPECIFIED)
    };
}

pub fn source(to: SocketAddr) -> Option<IpAddr> {
    let probe = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    probe.set_broadcast(true).ok()?;
    probe.connect(to).ok()?;
    Some(probe.local_addr().ok()?.ip())
}

fn tag(world: &str) -> [u8; 8] {
    let hash = wire::tagged(TAG, &[world.as_bytes()]);
    hash[..8].try_into().expect("eight bytes")
}

pub fn seal(key: &SigningKey, world: &str, frame: &Frame) -> Vec<u8> {
    let body = serde_json::to_vec(frame).expect("a frame always serializes");
    let digest = wire::tagged(DOMAIN, &[world.as_bytes(), &body]);
    let mut out = Vec::with_capacity(HEAD + body.len());
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&tag(world));
    out.extend_from_slice(key.verifying_key().as_bytes());
    out.extend_from_slice(&key.sign(&digest).to_bytes());
    out.extend_from_slice(&body);
    out
}

fn sender(bytes: &[u8], world_tag: &[u8; 8]) -> Option<[u8; 32]> {
    if bytes.len() <= HEAD
        || bytes.len() > DATAGRAM_MAX
        || &bytes[..4] != MAGIC
        || &bytes[4..12] != world_tag
    {
        return None;
    }
    bytes[12..44].try_into().ok()
}

pub fn unseal(bytes: &[u8], world: &str) -> Option<(String, Frame)> {
    let key = sender(bytes, &tag(world))?;
    let body = &bytes[HEAD..];
    let signature = Signature::from_slice(&bytes[44..HEAD]).ok()?;
    let verifier = VerifyingKey::from_bytes(&key).ok()?;
    let digest = wire::tagged(DOMAIN, &[world.as_bytes(), body]);
    if verifier.is_weak() || verifier.verify(&digest, &signature).is_err() {
        return None;
    }
    Some((hex::encode(key), serde_json::from_slice(body).ok()?))
}

struct Gate {
    tokens: f64,
    at: u64,
}

impl Gate {
    fn take(&mut self, now: u64, per_s: f64, burst: f64) -> bool {
        let gained = now.saturating_sub(self.at) as f64 * per_s / 1000.0;
        self.at = self.at.max(now);
        self.tokens = (self.tokens + gained).min(burst);
        if self.tokens < 1.0 {
            return false;
        }
        self.tokens -= 1.0;
        true
    }
}

struct Mate {
    addr: SocketAddr,
    sid: u64,
    sure: bool,
    heard: u64,
    greeted: u64,
    probed: u64,
    ask: u64,
    theirs: u64,
    echoed: u64,
    greet_seq: u64,
    pos_seq: u64,
}

pub struct Lan {
    key: SigningKey,
    world: String,
    tag: [u8; 8],
    me: [u8; 32],
    sid: u64,
    loopback: bool,
    active: bool,
    hello_at: u64,
    hellos: u32,
    greet_seq: u64,
    asked: u64,
    mates: BTreeMap<String, Mate>,
    gates: BTreeMap<IpAddr, Gate>,
    all: Gate,
}

pub type Out = Vec<(SocketAddr, Vec<u8>)>;

impl Lan {
    pub fn new(key: SigningKey, world: &str, sid: u64, loopback: bool) -> Self {
        Self {
            me: *key.verifying_key().as_bytes(),
            key,
            world: world.to_owned(),
            tag: tag(world),
            sid,
            loopback,
            active: false,
            hello_at: 0,
            hellos: 0,
            greet_seq: 0,
            asked: 0,
            mates: BTreeMap::new(),
            gates: BTreeMap::new(),
            all: Gate {
                tokens: ALL_PER_S,
                at: 0,
            },
        }
    }

    pub fn wake(&mut self, active: bool) {
        self.active = active;
        self.hellos = 0;
        self.hello_at = 0;
    }

    fn frame(&self, frame: &Frame) -> Vec<u8> {
        seal(&self.key, &self.world, frame)
    }

    fn greet(
        &mut self,
        id: &str,
        to: Option<SocketAddr>,
        now: u64,
    ) -> Option<(SocketAddr, Vec<u8>)> {
        self.greet_seq = now.max(self.greet_seq + 1);
        let (sid, seq) = (self.sid, self.greet_seq);
        let mate = self.mates.get_mut(id)?;
        match to {
            Some(_) => mate.probed = now,
            None => {
                mate.greeted = now;
                mate.echoed = mate.theirs;
            }
        }
        let (addr, ask, echo) = (to.unwrap_or(mate.addr), mate.ask, mate.theirs);
        let frame = Frame::Greet {
            sid,
            ask,
            echo,
            seq,
        };
        Some((addr, self.frame(&frame)))
    }

    pub fn tick(&mut self, now: u64) -> (bool, Out) {
        self.mates
            .retain(|_, mate| now.saturating_sub(mate.heard) < FORGET_MS);
        self.gates
            .retain(|_, gate| now.saturating_sub(gate.at) < FORGET_MS);
        if !self.active {
            return (false, Vec::new());
        }
        let every = if self.hellos < EAGER {
            EAGER_MS
        } else {
            HELLO_MS
        };
        let hello = now.saturating_sub(self.hello_at) >= every;
        if hello {
            self.hello_at = now;
            self.hellos += 1;
        }
        let due: Vec<String> = self
            .mates
            .iter()
            .filter(|(_, mate)| now.saturating_sub(mate.greeted) >= GREET_MS)
            .map(|(id, _)| id.clone())
            .collect();
        let out = due
            .iter()
            .filter_map(|id| self.greet(id, None, now))
            .collect();
        (hello, out)
    }

    pub fn hello(&self) -> Vec<u8> {
        self.frame(&Frame::Hello { sid: self.sid })
    }

    fn admit(&mut self, from: SocketAddr, now: u64) -> bool {
        if !near(from.ip(), self.loopback)
            || !self.gates.contains_key(&from.ip()) && self.gates.len() >= GATES_MAX
        {
            return false;
        }
        let gate = self.gates.entry(from.ip()).or_insert(Gate {
            tokens: GATE_BURST,
            at: now,
        });
        gate.take(now, GATE_PER_S, GATE_BURST) && self.all.take(now, ALL_PER_S, ALL_PER_S)
    }

    fn meet(&mut self, id: &str, from: SocketAddr, sid: u64, now: u64) -> bool {
        if self.mates.contains_key(id) {
            return true;
        }
        if self.mates.len() >= MATES_MAX {
            let stale = self
                .mates
                .iter()
                .filter(|(_, mate)| !mate.sure || now.saturating_sub(mate.heard) >= LIVE_MS)
                .min_by_key(|(_, mate)| mate.heard)
                .map(|(id, _)| id.clone());
            match stale {
                Some(stale) => self.mates.remove(&stale),
                None => return false,
            };
        }
        self.asked += 1;
        let secret = self.key.to_bytes();
        let parts: [&[u8]; 4] = [
            &secret,
            &self.sid.to_le_bytes(),
            id.as_bytes(),
            &self.asked.to_le_bytes(),
        ];
        let ask = wire::tagged(ASK, &parts);
        let mate = Mate {
            addr: from,
            sid,
            sure: false,
            heard: now,
            greeted: 0,
            probed: 0,
            ask: u64::from_le_bytes(ask[..8].try_into().expect("eight bytes")),
            theirs: 0,
            echoed: 0,
            greet_seq: 0,
            pos_seq: 0,
        };
        self.mates.insert(id.to_owned(), mate);
        true
    }

    pub fn hear(&mut self, from: SocketAddr, bytes: &[u8], now: u64) -> (Out, Option<Event>) {
        let mut out = Vec::new();
        if !self.active || sender(bytes, &self.tag).is_none_or(|key| key == self.me) {
            return (out, None);
        }
        if !self.admit(from, now) {
            return (out, None);
        }
        let Some((id, frame)) = unseal(bytes, &self.world) else {
            return (out, None);
        };
        match frame {
            Frame::Hello { sid } => {
                if !self.meet(&id, from, sid, now) {
                    return (out, None);
                }
                let mate = self.mates.get_mut(&id).expect("just met");
                if !mate.sure {
                    mate.addr = from;
                    mate.sid = sid;
                    mate.heard = now;
                    if now.saturating_sub(mate.greeted) >= EAGER_MS {
                        out.extend(self.greet(&id, None, now));
                    }
                } else if (mate.addr != from || mate.sid != sid)
                    && now.saturating_sub(mate.probed) >= GREET_MS
                {
                    out.extend(self.greet(&id, Some(from), now));
                }
                (out, None)
            }
            Frame::Greet {
                sid,
                ask,
                echo,
                seq,
            } => {
                if !self.meet(&id, from, sid, now) {
                    return (out, None);
                }
                let mate = self.mates.get_mut(&id).expect("just met");
                if seq <= mate.greet_seq {
                    return (out, None);
                }
                mate.greet_seq = seq;
                if echo == mate.ask {
                    mate.sure = true;
                    mate.sid = sid;
                    mate.addr = from;
                    mate.heard = now;
                    mate.theirs = ask;
                } else if !mate.sure {
                    mate.sid = sid;
                    mate.addr = from;
                    mate.heard = now;
                    mate.theirs = ask;
                } else {
                    if now.saturating_sub(mate.probed) >= GREET_MS {
                        out.extend(self.greet(&id, Some(from), now));
                    }
                    return (out, None);
                }
                let wait = if echo == mate.ask { GREET_MS } else { EAGER_MS };
                if mate.echoed != mate.theirs || now.saturating_sub(mate.greeted) >= wait {
                    out.extend(self.greet(&id, None, now));
                }
                (out, None)
            }
            Frame::Pos {
                sid,
                seq,
                time,
                at,
                name,
                extra,
            } => {
                let Some(mate) = self.known(&id, from, sid, seq) else {
                    return (out, None);
                };
                mate.heard = now;
                mate.pos_seq = seq;
                let name = name.chars().take(NAME_MAX_CHARS).collect();
                let event = Event::Pos {
                    id,
                    name,
                    seq,
                    time,
                    at,
                    extra,
                };
                (out, Some(event))
            }
            Frame::Bye { sid, seq } => {
                if self.known(&id, from, sid, seq).is_none() {
                    return (out, None);
                }
                self.mates.remove(&id);
                (out, Some(Event::Bye { id, seq }))
            }
        }
    }

    fn known(&mut self, id: &str, from: SocketAddr, sid: u64, seq: u64) -> Option<&mut Mate> {
        let fresh = |mate: &&mut Mate| {
            mate.sure && mate.sid == sid && mate.addr == from && seq > mate.pos_seq
        };
        self.mates.get_mut(id).filter(fresh)
    }

    fn live(&self, now: u64) -> impl Iterator<Item = (&String, &Mate)> {
        self.mates
            .iter()
            .filter(move |(_, mate)| mate.sure && now.saturating_sub(mate.heard) < LIVE_MS)
    }

    pub fn reach(&self, now: u64) -> usize {
        self.live(now).count()
    }

    pub fn reaches(&self, id: &str, now: u64) -> bool {
        self.live(now).any(|(mate, _)| mate == id)
    }

    fn to_all(&self, frame: &Frame, now: u64) -> Out {
        let bytes = self.frame(frame);
        if bytes.len() > DATAGRAM_MAX {
            return Vec::new();
        }
        self.live(now)
            .filter(|(_, mate)| near(mate.addr.ip(), self.loopback))
            .map(|(_, mate)| (mate.addr, bytes.clone()))
            .collect()
    }

    pub fn pos(
        &self,
        seq: u64,
        time: u64,
        at: Sample,
        name: &str,
        extra: Vec<(u64, Value)>,
        now: u64,
    ) -> Out {
        let frame = Frame::Pos {
            sid: self.sid,
            seq,
            time,
            at,
            name: name.to_owned(),
            extra,
        };
        self.to_all(&frame, now)
    }

    pub fn bye(&self, seq: u64, now: u64) -> Out {
        self.to_all(&Frame::Bye { sid: self.sid, seq }, now)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const T: u64 = 1_000_000_000;

    fn lan(n: u8) -> Lan {
        let mut lan = Lan::new(
            SigningKey::from_bytes(&[n; 32]),
            "w",
            u64::from(n) * 77,
            false,
        );
        lan.wake(true);
        lan
    }

    fn addr(last: u8) -> SocketAddr {
        (Ipv4Addr::new(192, 168, 1, last), PORT).into()
    }

    fn at(x: f32) -> Sample {
        Sample(x, 0.0, 0.0, 0.0, 0, 0.0)
    }

    fn id(lan: &Lan) -> String {
        hex::encode(lan.me)
    }

    fn pass(from_addr: SocketAddr, to: &mut Lan, out: Out, now: u64) -> Out {
        let mut back = Vec::new();
        for (_, bytes) in out {
            back.extend(to.hear(from_addr, &bytes, now).0);
        }
        back
    }

    fn shake(a: &mut Lan, b: &mut Lan, now: u64) -> Vec<Vec<u8>> {
        let hello = vec![(addr(255), a.hello())];
        let greet = pass(addr(1), b, hello, now);
        assert_eq!(greet.len(), 1);
        assert_eq!(greet[0].0, addr(1));
        let answer = pass(addr(2), a, greet, now);
        assert_eq!(answer.len(), 1);
        let sealed = pass(addr(1), b, answer.clone(), now);
        assert_eq!(sealed.len(), 1);
        let quiet = pass(addr(2), a, sealed, now);
        assert!(quiet.is_empty());
        answer.into_iter().map(|(_, bytes)| bytes).collect()
    }

    #[test]
    fn two_players_shake_hands_and_then_hear_positions() {
        let (mut a, mut b) = (lan(1), lan(2));
        assert_eq!(a.reach(T), 0);
        assert!(a.pos(1, 1, at(1.0), "Ada", vec![], T).is_empty());
        shake(&mut a, &mut b, T);
        assert!(a.reaches(&id(&b), T) && b.reaches(&id(&a), T));
        let sent = a.pos(
            T,
            T,
            at(1.0),
            "Ada",
            vec![(5, serde_json::json!({"k": "stone"}))],
            T,
        );
        assert_eq!(sent.len(), 1);
        assert_eq!(sent[0].0, addr(2));
        let (_, event) = b.hear(addr(1), &sent[0].1, T);
        let Some(Event::Pos {
            id: from,
            name,
            time,
            extra,
            ..
        }) = event
        else {
            panic!("no position");
        };
        assert_eq!(
            (from, name.as_str(), time, extra.len()),
            (id(&a), "Ada", T, 1)
        );
    }

    #[test]
    fn a_position_from_an_unproven_or_wrong_address_is_dropped() {
        let (mut a, mut b, mut c) = (lan(1), lan(2), lan(3));
        let early = Lan::pos(&a, T, T, at(1.0), "Ada", vec![], T);
        assert!(early.is_empty());
        let frame = Frame::Pos {
            sid: a.sid,
            seq: T,
            time: T,
            at: at(1.0),
            name: "Ada".into(),
            extra: vec![],
        };
        let bytes = seal(&a.key, "w", &frame);
        assert_eq!(b.hear(addr(1), &bytes, T).1, None);
        shake(&mut a, &mut b, T);
        assert!(b.hear(addr(1), &bytes, T).1.is_some());
        assert_eq!(b.hear(addr(9), &bytes, T).1, None);
        let forged = seal(&c.key, "w", &frame);
        assert_eq!(b.hear(addr(1), &forged, T).1, None);
        let mut bent = bytes.clone();
        *bent.last_mut().unwrap() ^= 1;
        assert_eq!(b.hear(addr(1), &bent, T).1, None);
        let elsewhere = seal(&a.key, "other", &frame);
        assert_eq!(b.hear(addr(1), &elsewhere, T).1, None);
        shake(&mut c, &mut b, T);
    }

    #[test]
    fn packets_from_outside_the_local_network_are_dropped_and_nothing_is_sent_there() {
        let (mut a, mut b) = (lan(1), lan(2));
        let far: SocketAddr = (Ipv4Addr::new(8, 8, 8, 8), PORT).into();
        let (out, event) = b.hear(far, &a.hello(), T);
        assert!(out.is_empty() && event.is_none());
        assert_eq!(b.mates.len(), 0);
        for ip in [
            [10, 1, 2, 3],
            [172, 16, 0, 1],
            [192, 168, 0, 1],
            [169, 254, 3, 4],
        ] {
            assert!(near(IpAddr::V4(ip.into()), false));
        }
        for ip in [
            [8, 8, 8, 8],
            [100, 64, 0, 1],
            [172, 32, 0, 1],
            [127, 0, 0, 1],
            [224, 0, 0, 1],
        ] {
            assert!(!near(IpAddr::V4(ip.into()), false));
        }
        assert!(near(IpAddr::V4(Ipv4Addr::LOCALHOST), true));
        assert!(!near("fe80::1".parse().unwrap(), false));
        shake(&mut a, &mut b, T);
        a.mates.get_mut(&id(&b)).unwrap().addr = far;
        assert!(a.pos(T, T, at(1.0), "Ada", vec![], T).is_empty());
    }

    #[test]
    fn a_recorded_session_opens_nothing_later() {
        let (mut a, mut b) = (lan(1), lan(2));
        let hello = a.hello();
        let answer = shake(&mut a, &mut b, T).remove(0);
        let pos = a.pos(T, T, at(1.0), "Ada", vec![], T).remove(0).1;
        assert!(b.hear(addr(1), &pos, T).1.is_some());
        assert_eq!(b.hear(addr(1), &pos, T + 1).1, None);
        let (out, event) = b.hear(addr(7), &answer, T + 20);
        assert!(out.is_empty() && event.is_none());
        assert_eq!(b.mates[&id(&a)].addr, addr(1));
        let mut again = Lan::new(SigningKey::from_bytes(&[2; 32]), "w", 999, false);
        again.wake(true);
        b.tick(T + 2 * FORGET_MS);
        assert!(b.mates.is_empty());
        for (lan, now) in [(&mut again, T + 5000), (&mut b, T + 2 * FORGET_MS)] {
            for bytes in [&hello, &answer, &pos] {
                assert_eq!(lan.hear(addr(1), bytes, now).1, None);
            }
            assert!(!lan.reaches(&id(&a), now));
            assert!(lan.pos(now, now, at(1.0), "Bruno", vec![], now).is_empty());
        }
    }

    #[test]
    fn a_restarted_player_is_taken_back_and_an_old_greeting_cannot_undo_it() {
        let (mut a, mut b) = (lan(1), lan(2));
        let old = shake(&mut a, &mut b, T).remove(0);
        let mut new = Lan::new(SigningKey::from_bytes(&[1; 32]), "w", 4242, false);
        new.wake(true);
        let now = T + 5000;
        let probe = b.hear(addr(1), &new.hello(), now).0;
        assert_eq!(probe.len(), 1);
        assert!(b.reaches(&id(&a), T + 100) && b.mates[&id(&a)].sid != 4242);
        let answer = pass(addr(2), &mut new, probe, now);
        let sealed = pass(addr(1), &mut b, answer, now);
        pass(addr(2), &mut new, sealed, now);
        assert!(new.reaches(&id(&b), now) && b.mates[&id(&a)].sid == 4242);
        let (out, _) = b.hear(addr(1), &old, now + 10);
        assert!(out.is_empty());
        assert!(b.mates[&id(&a)].sure && b.mates[&id(&a)].sid == 4242);
        let pos = new.pos(now, now, at(2.0), "Ada", vec![], now).remove(0).1;
        assert!(b.hear(addr(1), &pos, now).1.is_some());
    }

    #[test]
    fn a_flood_from_one_address_is_cut_off_before_signatures_are_checked() {
        let (a, mut b) = (lan(1), lan(2));
        let hello = a.hello();
        let answered = (0..1000)
            .filter(|_| !b.hear(addr(1), &hello, T).0.is_empty())
            .count();
        assert_eq!(answered, 1);
        assert!(b.gates[&addr(1).ip()].tokens < 1.0);
        let other = lan(3);
        assert_eq!(b.hear(addr(1), &other.hello(), T).0.len(), 0);
        assert_eq!(b.hear(addr(3), &other.hello(), T).0.len(), 1);
        let huge = vec![0u8; DATAGRAM_MAX + 1];
        assert!(b.hear(addr(4), &huge, T).0.is_empty());
        for n in 0..=255u8 {
            for m in 0..2u8 {
                let mut seed = [9u8; 32];
                seed[..2].copy_from_slice(&[n, m]);
                let key = SigningKey::from_bytes(&seed);
                let from: SocketAddr = (Ipv4Addr::new(10, 0, m, n), PORT).into();
                b.hear(from, &seal(&key, "w", &Frame::Hello { sid: 1 }), T);
            }
        }
        assert!(b.mates.len() <= MATES_MAX && b.gates.len() <= GATES_MAX);
    }

    #[test]
    fn a_silent_player_is_no_longer_sent_to_and_a_goodbye_ends_it_at_once() {
        let (mut a, mut b) = (lan(1), lan(2));
        shake(&mut a, &mut b, T);
        assert_eq!(
            a.pos(T, T, at(1.0), "Ada", vec![], T + LIVE_MS - 1).len(),
            1
        );
        assert_eq!(a.pos(T, T, at(1.0), "Ada", vec![], T + LIVE_MS).len(), 0);
        let (hello, greets) = a.tick(T + GREET_MS);
        assert!(hello);
        assert_eq!(greets.len(), 1);
        let back = pass(addr(1), &mut b, greets, T + GREET_MS);
        pass(addr(2), &mut a, back, T + GREET_MS);
        let bye = b.bye(T + 1500, T + 1500);
        assert_eq!(bye.len(), 1);
        let (_, event) = a.hear(addr(2), &bye[0].1, T + 1500);
        assert_eq!(
            event,
            Some(Event::Bye {
                id: id(&b),
                seq: T + 1500
            })
        );
        assert_eq!(a.reach(T + 1500), 0);
        a.tick(T + FORGET_MS * 2);
        assert!(a.mates.is_empty());
        a.wake(false);
        assert_eq!(a.tick(T + FORGET_MS * 3), (false, vec![]));
        assert!(a.hear(addr(2), &b.hello(), T + FORGET_MS * 3).0.is_empty());
    }

    #[test]
    fn two_sockets_on_this_machine_find_each_other() {
        let config = Config {
            bind: (Ipv4Addr::LOCALHOST, 0).into(),
            span: 1,
            hello: vec![],
            loopback: true,
        };
        let (one, two) = (open(&config).unwrap(), open(&config).unwrap());
        let (mut a, mut b) = (lan(1), lan(2));
        a.loopback = true;
        b.loopback = true;
        one.send_to(&a.hello(), two.local_addr().unwrap()).unwrap();
        let mut buffer = [0u8; 2048];
        for _ in 0..3 {
            for (socket, lan) in [(&two, &mut b), (&one, &mut a)] {
                if let Ok((size, from)) = socket.recv_from(&mut buffer) {
                    for (to, bytes) in lan.hear(from, &buffer[..size], T).0 {
                        socket.send_to(&bytes, to).unwrap();
                    }
                }
            }
        }
        assert!(a.reaches(&id(&b), T) && b.reaches(&id(&a), T));
        assert_eq!(one.ttl().unwrap(), 1);
    }
}
