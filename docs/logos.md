# Logos networking: channel, chat, presence

Code: `module/rust-lib/core` (messages, hunt, work), `module/rust-lib/src/node.rs` (delivery module) and `chain/` (channel). This document separates what was read in upstream source, what was run, and what is only designed.

## Sources checked

| Component | Revision read | Used by the prototype |
|---|---|---|
| logos-rust-sdk | 263d1c4 | the revision logos-module-builder 0.3.1 stages |
| logos-delivery-module | 6fa2014 (0.5.0) and the released 0.4.2 LIDL | release v0.4.2 |
| logos-chat-module | 0e93ae0 (0.4.1) | not used, see Chat |
| logos-zone-sdk (channel SDK) | 93966c9 | yes, in `chain/` |
| logos-blockchain (node) | 445493b (tag 0.4.0), the revision zone-sdk pins | release binary 0.4.0 |

## What the APIs really are

### logos-rust-sdk
- A module is a Rust trait plus `logos_module_install()`; `metadata.json` `codegen.rust` makes the builder derive the LIDL, generate the scaffold and link the crate. No `build.rs`.
- Dependencies are called through generated clients: `modules().delivery_module.send_async(..)`, `on_message_received()` returns a blocking iterator of events.
- A LIDL `result` arrives as `{success, value, error}` JSON. `Ok` from the client only means the call arrived; the envelope must be checked.
- Calls time out after 20 s by default. Delivery calls are made with the `_async` twins so a module method never blocks on the network.
- `context()` gives `module_path` and a writable `instance_persistence_path`.

### delivery_module
- `createNode(cfgJson)`, `start()`, `subscribe(topic)`, `send(topic, bytes) -> hash`, `getConnectionStatus()`, `storeQuery(..)`.
- Events: `messageReceived(hash, topic, payload, source, ts)` with `source` = `live` or `history`, `nodeStarted`, `messageSent`, `messagePropagated`, `messageError`, `connectionStateChanged`.
- One node per host process, shared by every module that loads it. A second `createNode` is refused; the first caller's settings win.
- `send` always sets `ephemeral: false`. Position updates are therefore stored by Store nodes and can come back as `history`; receivers must drop those.
- Depends on `rln_module` (and so `rln_lez_module`, `membership_allocation_client_module`) even when RLN is off. `libp2p_module` is optional.
- Presets: `logos.dev` runs without RLN. `logos.test` needs an RLN membership to send (600 s epochs, 100 to 600 messages).
- 0.4.2 also has `channelCreate/channelSend` (reliable channels). They are absent from the 0.5.0 header, so the design does not use them.

### chat_module
- End-to-end encrypted 1:1 and group conversations on top of delivery_module.
- `init` publishes an account to a contact registry at `devnet.chat-kc.logos.co` and fails if it is unreachable.
- There is no public room: a member must know each newcomer's address and call `add_group_members`, which applies about two minutes later.

### Channel SDK (zone-sdk)
- `ZoneSequencer::init(channel, ed25519_key, node, FundingConfig, checkpoint)`, drive `next_event()`, `handle().publish(bytes)`.
- No separate reader. Reading uses `adapter::Node`: `zone_messages_in_blocks(slot_from, slot_to, channel)` for finalized blocks, `zone_messages_in_block(id, channel)` above the last irreversible block.
- `NodeHttpClient` talks to a node's HTTP API. `module-backend` implements the same trait over `blockchain_module`.
- Fees come from a wallet key the node holds.
- On the node, an inscription enters a block only if its signer is the channel's accredited key on turn. Run on a local 0.4.0 node: the mempool answers OK to a transaction from another key, then the block builder drops it with `UnauthorizedSigner` (visible only at TRACE). An OK from the node, or a hit on `/cryptarchia/transaction/{id}`, is therefore no proof of posting; only finalization is.
- The SDK does not send a post for a channel whose keys exclude the signer: `publish` returns success and the post stays pending, so `chain/` checks the channel's keys itself and exits with an error.
- At 445493b the first inscription creates the channel with its signer as the only key. Current node master instead requires the channel to be configured first, so a node upgrade needs that extra step.

## What was run: the messaging module
On 2026-12-25, two headless `logosctl` 1.0.0 hosts on one machine, each with its own `delivery_module` 0.4.2 Edge node and player key, `glassworks_net` 0.1.0 and the public `logos.dev` network. Driven with `logosctl call`.

| Case | Result |
|---|---|
| Install | `net#lgx` provides only `linux-amd64-dev`, which the released host refuses. `net#lgx-portable` provides `linux-amd64` and installs. |
| `join` when the module creates the node | online in about 25 s |
| `join` when a delivery node already runs | reuses it, online within 5 s |
| `place`, both directions | seen by the other side. 37 moves at about 1 Hz from A to B: median 0.5 s and worst 6.3 s, 29 seen by polling (skipped polls and lost messages were not told apart). |
| `say`, both directions | received, usually in under 1 s |
| Chat and claims sent before a host restart | came back from Store after rejoining. A player's own old lines are not restored. |
| `leave`, 30 s silence | peer removed at once, or after 30 s |
| Change of world | nothing from the old world is shown, its topics are unsubscribed |
| `load_hunt` | a wrong organiser key or an altered file is refused |
| `inspect` | one thread at 0.95 core. The default work (32 MiB, 400 steps) took about 11 s. `cancel` works, and chat goes on meanwhile. |
| `claim` | received by the other side; `glassworks-cli judge` says FOUND for the treasure and "not the treasure" for another item, with the right player |

Not run: Basecamp or any UI, two machines or separate networks, more than two players, `logos.test` and RLN, a network loss during play, claims carried from messaging to the channel.

`rln_lez_module` 6.3.2 dies with signal 4 (illegal instruction) on this CPU. `logosctl module load` then reports `MODULE_LOAD_FAILED` although `glassworks_net` and `delivery_module` are loaded. `logos.dev` does not need it.

## Design

### Choice 1 (for the user): who writes to the game channel
Players cannot post to a shared channel directly, because only accredited keys can inscribe.

| Option | Result |
|---|---|
| A. Organiser relay (dropped: the user wants each player to post and pay) | Players send a signed claim over messaging; the organiser's sequencer inscribes it. One key, one fee wallet, players need no node or funds. The relay can delay, reorder or drop, but cannot forge a claim. |
| B. Ship the channel key in the game | Rejected. Anyone could also reconfigure the channel and lock everyone out. |
| C. Accredit every player | Rejected for now: the organiser reconfigures the channel for each new player, and posting waits for a turn. |
| D. Each player posts, one new channel per claim (chosen by the user) | Players pay their own fees and need a node with funds, through `blockchain_module`. Readers scan the blocks for valid claims, so no list of channels is needed. See `docs/design.md`. |

### Treasure commitment
```
item_hash = SHA256(tag, world, seed, item_id)
result    = steps x Argon2id(mem_kib, t=1, p=1) chained from item_hash
item_key  = Ed25519 key with seed SHA256(tag, result)
answer    = { salt, public half of item_key for the treasure item }   (secret of the organiser)
treasure  = SHA256(tag, salt, key)   (published)
claim     = player signature over { world, public item_key, item_key signature over (world, player) }
```
- The organiser's announcement is signed and carries world, seed, work parameters, `treasure` and hints. It is the first inscription of the channel.
- Neither `result` nor the item key is ever sent. A claim copied by another player fails, because the inner signature names the first player.
- The claim does not name the item.
- A player chooses which worked items to claim: some, all or none, because every claim costs gas. The work does not show the answer.
- Only the organiser can judge a claim. The verdict for the treasure carries the salt, and every client checks it against `treasure`. The chain gives a public order, so the first valid claim in channel order wins.
- Work runs on one thread. Default `mem_kib=32768, steps=400`.

What a cheater can still do:
- Read the source, enumerate every item of the seeded world and run the work on all cores or many machines. Cost is `items x one item / cores`. Memory hardness limits, but does not remove, hardware advantage. Hints narrow the search for honest and dishonest players alike.
- Share a `result` with a friend, who can then claim it.
- The organiser knows the answer and, as relay, controls ordering and can censor.
- Spam: anyone can make keys and send claims. The relay must rate limit per sender and keep one entry per (player, item key). Wrong claims cost fees if all of them are inscribed.

### Chat (choice 2, for the user)
Signed messages on a delivery content topic, not `chat_module`: the game needs an open room that a newcomer sees immediately. The cost is that chat is public and not encrypted. If private chat is wanted, `chat_module` can be added beside it.

### Topics and envelope
`/glassworks/1/chat-<world>/json`, `.../move-<world>/json`, `.../claims-<world>/json`.
```
{"b": "<body JSON as a string>", "k": "<ed25519 public hex>", "s": "<signature hex>"}
```
- The signature covers the exact body string, not `k`, so `k` must be lowercase hex; otherwise the same message could be replayed under another spelling of the sender.
- Anyone can replay a signed message. Chat duplicates and older moves are dropped, but a recorded move can show a departed player again for up to two minutes. The claims list keeps the last 256 and is not judged, so spam can push real claims out of it.
- The sender id is the key; names are labels and can be copied, so the UI should show a short key beside a name.
- Bodies: `chat {world,name,seq,text}`, `move {world,name,seq,p,yaw,anim}`, `leave {world,seq}`, `claim {world,key,proof}`, `hunt {..}`.
- Messages over 4096 bytes are dropped. Names are cut to 24 characters and chat to 280, with control and bidi override characters removed.
- Each player's key is 32 random bytes in `instance_persistence_path/player.key`, mode 0600.

### Presence
- A move is sent at most once a second while moving and every 10 s while still. A peer vanishes after 30 s of silence or on `leave`.
- `seq` is the sender's millisecond clock, forced to increase. Older moves, historic moves and moves more than 120 s from the local clock are dropped. A clock more than two minutes wrong makes a player invisible.
- One token bucket (600 per 600 s, burst 20) covers moves and chat; moves leave 5 tokens for chat. 600 is the highest rate the `logos.test` relay registry grants, and equals one message a second. Claims and `leave` are not counted by the bucket.
- 1 Hz means the game must interpolate. Faster updates need a network without this limit.
- A move that arrives after its sender's later `leave` is dropped, because delivery can be seconds late and out of order.
- At most 64 peers are kept. There is no anti-cheat for positions.

### Network (choice 3)
`logos.dev` by default, because it needs no RLN membership. It is the integration fleet and may break. `logos.test` needs memberships and funds, which need the user's approval.

### Module interface
`join(world, name, preset)`, `say(text)`, `place(x,y,z,yaw,anim)`, `leave()`, `snapshot()` (link state, peers, chat, claims, work progress), `load_hunt(announcement, organiser)`, `inspect(item)`, `cancel()`, `claim(item)`.
Loading a different hunt stops running work and forgets finished work. `cancel` returns whether work was running. Joining clears the claims list. After `leave` the old topics stay subscribed until another world is joined.
The game polls `snapshot()`. Events can replace polling later.

## Integration
- One module, `treasure_hunt`. `core/src/session.rs` connects the game to the network, saves finished work and posts all claims or none. `core/src/game.rs` starts the game.
- Differences from the design above: a `move` carries a path of up to 16 samples `[x, y, z, yaw, state, speed]`, 0.2 s apart, sent every 1.4 s. The organiser signs `verdict {world,player,key,found,place}` on the topic `board-<world>`. `place` counts the claims with the same `found`, so the first finder of the treasure has place 1.
- The module lists `delivery_module` 0.4.2 in `dependencies`. Basecamp needs it and its RLN modules installed. They are in the public catalog.
- The delivery config is `logos.dev`, or the file named in `GLASSWORKS_DELIVERY_CONFIG`.
- `tools/net.sh` tests two hosts on a private two-node cluster. `tools/meet.sh test` tests the same without Logos.
- The relay from the claims topic to the channel is not automated yet.
