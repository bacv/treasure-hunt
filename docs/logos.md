# Logos networking: channel, chat, presence

Code: rules, wire format and work in `module/rust-lib/core`, the Basecamp module in `module/rust-lib`, channel access and the relay in `chain/`. This document separates what was read in upstream source, what was run, and what is only designed.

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

### logosctl 1.0.0
Read off the running tool, because its help does not say it.
- `logosctl call delivery_module send <topic> <text>`: the UTF-8 bytes of the argument are the payload, also when it is JSON. `@file` sends the content of a file. `{"_bytes": ..}` is not decoded.
- `logosctl watch delivery_module` prints one JSON line per event with positional names: `{"event":"messageReceived","data":{"arg0":hash,"arg1":topic,"arg2":{"_bytes":payload},"arg3":source,"arg4":ts}}`. `_bytes` is base64url without padding.
- `--event` did not filter, and each event was printed once for every watcher that had been attached, so readers must filter and deduplicate.
- `watch` exits when the daemon stops. A call takes about 0.2 s.
- A restarted daemon has a new peer id unless a node key is configured, so nodes that used it as entry node do not find it again.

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

## What was run: the first messaging module
This was `glassworks_net`, since merged into `treasure_hunt`.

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

Not run: Basecamp or any UI, two machines or separate networks, more than two players, `logos.test` and RLN, a network loss during play.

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
- Spam: anyone can make keys and send claims. See the relay below.

### Relay
`glassworks-chain relay <config.json>`. The rules are in `module/rust-lib/core/src/relay.rs` and do no I/O; `chain/src/relay.rs` joins them to the channel and `chain/src/mail.rs` to `delivery_module` through `logosctl`.

1. It reads the whole channel. The first inscription must be the announcement of its own hunt; it posts the announcement if the channel is empty and refuses any other channel.
2. A claim from the claims topic is checked with `Hunt::judge` and must have exactly the bytes the game would write, so it cannot be padded to raise the fee. It is kept once per (player, item key).
3. Claims are posted one per player in turn. A claim with the treasure key goes first and is outside every limit on wrong claims.
4. When a claim is finalized its place is counted from the channel and a signed `verdict` is sent to the board topic. Nothing is announced before that.

`place` is what the HUD shows: for a treasure claim the rank among finders (1 is the first finder), for any other claim its number among all claims in the channel. `glassworks-chain read` and `glassworks-local` count the same way.

| Limit (`limits` in the config) | Default | When reached |
|---|---|---|
| `per_player` wrong claims, for the whole hunt | 256 (the world has 217 items) | refused |
| `waiting` wrong claims in memory | 8192 | the longest line gives way to a shorter one, otherwise refused |
| `posts_per_hour` and `burst` of wrong claims | 1200 and 256 | they wait |
| `posts` of wrong claims, for the whole hunt | 20000 | refused |
| `finders` | 1024 | refused |
| `ahead`, posted but not yet final | 256 | they wait |
| `max_tx_fee` and `unmined`, set beside `limits` | 1000000 and 1 | the post waits |

- A restart rebuilds places and posted claims from the channel. The state folder holds the claims still waiting and how many verdicts were sent, saved within a second of a change. Without it nothing is posted twice, all verdicts are sent again, and claims not yet posted are lost until the players send them again.
- A claim that is already in the channel is answered with its verdict again, at most one repeat every 2 s in total.
- The game sends a claim again about 5 s after `delivery_module` refused it, and otherwise after 20 minutes without a verdict, then at doubling intervals. `delivery_module` does refuse: before its node has started (`NotStarted`), and in a burst (`QueueFull`, seen with 8 senders at once). This also covers claims lost on the way, refused by the relay, or received while the relay was down.
- The game keeps only its own verdicts and those of finders. It used to keep the first 256 of anyone, so spam could hide the winner.

#### Running it
Start a daemon with `delivery_module` installed (`logosctl --config-dir <dir> daemon start --detach`), then run the relay with a config like this:
```
{
  "node": "http://127.0.0.1:18080",
  "channel": "<32 random bytes, hex>",
  "funding": "<public wallet key the node holds, hex>",
  "hunt": "game/hunt.json",
  "organiser_key": "/path/outside/git/organiser",
  "channel_key": "/path/outside/git/channel",
  "state": "/path/outside/git/state",
  "logosctl": ["/path/logosctl", "--config-dir", "/path/relay-session"],
  "delivery": {"mode": "Core", "preset": "logos.dev"}
}
```
- `organiser_key` is the seed that signed the announcement (`.work/organiser` from `tools/publish.sh`). `channel_key` signs inscriptions; use another key, so that a leak of one does not give the other. Both are 32 bytes of hex, and the relay refuses files that other users can read.
- Once the announcement is posted, players and readers need the channel id and the organiser's public key.
- It loads the module, creates and starts the node, and subscribes; if the daemon restarts it does so again. `SIGTERM` saves and stops.
- Only one relay per state folder. Do not run two relays on one channel.
- One wallet note pays for one post at a time, because the change is not spendable before it is mined. The relay therefore keeps one post unmined at once: at best one post per block, about 180 an hour with 20 s blocks. With several notes in the funding wallet set `"unmined"` in the config to their number. Do not set it higher: the wallet frees a reserved note after some blocks and then gives it to a second post, the two conflict, and the block builder drops one.
- Finality is 30 blocks here, so a verdict takes about 10 minutes at 20 s a block.

#### What it does not defend against
- Many keys. Anyone can make them, so a flood can take its share of the queue, use up `posts` and spend up to `posts` x `max_tx_fee`. Honest wrong claims are then slow or refused. The treasure claim still goes first.
- More than 1024 keys claiming with a shared treasure result: later finders are refused. The first ones are not affected.
- A flood that fills the messaging network itself, or a network that drops the claim before the relay hears it.
- Replays of old claims, which can delay repeated verdicts for others. New verdicts go first.
- The organiser, who knows the answer and can drop or reorder claims before they are posted.
- Loss of the channel key: its holder can write to the channel and reconfigure it.
- Someone else writing to the channel id before the announcement. The relay then stops with an error; choose another id.

A stronger limit is possible: the organiser can work all 217 items once and refuse keys that belong to no item. Not done.

### Chat (choice 2, for the user)
Signed messages on a delivery content topic, not `chat_module`: the game needs an open room that a newcomer sees immediately. The cost is that chat is public and not encrypted. If private chat is wanted, `chat_module` can be added beside it.

### Topics and envelope
`/glassworks/1/chat-<world>/json`, `.../move-<world>/json`, `.../claims-<world>/json`, `.../board-<world>/json`.
```
{"b": "<body JSON as a string>", "k": "<ed25519 public hex>", "s": "<signature hex>"}
```
- The signature covers the exact body string, not `k`, so `k` must be lowercase hex; otherwise the same message could be replayed under another spelling of the sender.
- Anyone can replay a signed message. Chat duplicates and older moves are dropped, but a recorded move can show a departed player again for up to two minutes.
- The sender id is the key; names are labels and can be copied, so the UI should show a short key beside a name.
- Bodies: `chat {world,name,seq,text}`, `move {world,name,seq,p,yaw,anim}`, `leave {world,seq}`, `claim {world,key,proof}`, `verdict {world,player,key,found,place}`, `hunt {..}`.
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
`launch()`, `status()`, `quit()`. The module joins the network by itself and talks to the game over a local socket (`core/src/game.rs`, `core/src/session.rs`). Set `GLASSWORKS_DELIVERY_CONFIG` to a file with a `createNode` config to use another network.

## What was run: the relay
On 2026-12-25, one machine, a local 0.4.0 chain (blocks about every 3 s, 30 to finality; node and relay under qemu, because this CPU lacks ADX), `logosctl` 1.0.0 hosts with `delivery_module` 0.4.2 on a private cluster. Nothing was posted to a public chain.

| Case | Result |
|---|---|
| Two `treasure_hunt` hosts with the real game, a third host for the relay, a test hunt with cheap work. Ada works the treasure, Bruno another item, both choose to post. | Both claims reached the relay, were posted, finalized after about 75 s and answered. Bruno's screen showed "Ada found the treasure first" and "Your claim no. 2 is on the channel. Not the treasure." |
| A correct and a wrong claim, wrong one sent first, plus a copied proof, a padded claim and garbage | two posts, the correct one first, places as in the channel; the other three dropped |
| `kill -9` of the relay twice with 21 claims under way, node frozen for 20 s | each of the 23 claims once in the channel, one announcement, all verdicts in channel order |
| State folder lost | nothing posted again, all verdicts sent again |
| Daemon of the relay stopped and started | the relay reconnected and took the next claim |
| An old claim sent again | its verdict came again within 1 s |
| Wrong organiser key, key file others can read, channel of another hunt, key that may not post, second relay on the same state | refused with a message |
| 217 claims of one player and 120 of 40 others at once, then the treasure claim | `delivery_module` refused 480 sends with `QueueFull`; repeated, all 338 were taken in. The treasure claim was posted after 3 others. Memory 107 MB under qemu. The run was stopped before all were posted, and it led to `unmined`. |
| 24 claims of one player, 12 of 4 others, the treasure claim last; then 12 more of two players and a `kill -9` | all 49 once in the channel, the treasure claim second, one announcement. 5 to 30 s per post on the loaded machine. |
| Load: 36 claims sent in 3 s, stage 4 (`run/relay/stage4b.log`) | winner posted, all claims taken in, final and announced after 1770 s. **Two checks fail, cause not yet found:** "each claim once on the channel" (43 lines counted) and "the other host got all verdicts" (24) |
| Fee | about 1500 per post on this chain |

Rules are covered by unit tests in `core/src/relay.rs` and `core/src/session.rs` (`cargo test` in `module/rust-lib/core`), the `logosctl` format by tests in `chain/src/mail.rs`.

Not run:
- The module package used in these runs was built before the last changes to `core/src/session.rs` and `src/node.rs` (own verdicts kept under spam, claims sent again). Those have unit tests and were type-checked against the generated module code, but not run in a built package.
- `logos.dev`, `logos.test` and RLN with the relay; two machines; Basecamp; a chain with a fork or reorganisation; a wallet with several notes; history from a Store node.
- The run with the real game used the relay before `unmined` was added; the last two rows used the final one. `glassworks-local` was compiled with the shared counting, not run.
- In these runs the game often printed that it was done and then did not exit. This is not a fault of the relay.

## Open
- Players cannot read the channel without a node; they trust the verdicts of the organiser, which anyone with a node can check with `glassworks-chain read`.
- `read` asks for 1000 slots at a time, so give it a slot near the start of the hunt: from slot 0 it needs thousands of requests. The relay reads the channel from its first slot at every start, 100000 at a time. A long-lived chain needs a stored checkpoint.
- Current node master needs the channel to be configured before the first inscription. The relay does not do that.
- Release builds must use the `lgx-portable` output. Basecamp needs `delivery_module` and its RLN chain installed.

## Integration
- One module, `treasure_hunt`. `core/src/session.rs` connects the game to the network, saves finished work and posts all claims or none. `core/src/game.rs` starts the game.
- Differences from the design above: a `move` carries a path of up to 16 samples `[x, y, z, yaw, state, speed]`, 0.2 s apart, sent every 1.4 s. The organiser signs `verdict {world,player,key,found,place}` on the topic `board-<world>`. For a treasure claim `place` is the rank among finders, so the first finder has place 1; for any other claim it is its number among all claims in the channel.
- The module lists `delivery_module` 0.4.2 in `dependencies`. Basecamp needs it and its RLN modules installed. They are in the public catalog.
- The delivery config is `logos.dev`, or the file named in `GLASSWORKS_DELIVERY_CONFIG`.
- `tools/net.sh` tests two hosts on a private two-node cluster. `tools/meet.sh test` tests the same without Logos.
- The organiser relay (`chain/`) posts claims from the claims topic to the channel.
