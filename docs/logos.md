# Logos networking: channel, chat, presence

Code: rules, wire format and work in `module/rust-lib/core`, the Basecamp module in `module/rust-lib`, channel access and the organiser judge in `chain/`. This document separates what was read in upstream source, what was run, and what is only designed.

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
- Mix: `logos.dev` and `logos.test` set the anonymity level `Preferred`. The node then mounts Mix, registers itself as a
  Mix hop under its announced address, and sends through Mix once it knows 4 Mix nodes ("Message successfully sent over
  mix"); before that it uses the plain path. `"messagingOverrides": {"anonymityLevel": "None"}` turns Mix off; `{"messagingOverrides": {"mix": false}}`
  beside the `logos.dev` preset turns it off too: measured by a second run, 0 sends over Mix, median about 0.35 s faster.
  The setting belongs to the node, so it covers moves, chat and claims alike. Mix keeps the service node from joining a sender's address to a message, so the module
  leaves it on. Run on 2026-12-25 on `logos.dev`, an Edge node receiving its own messages, 90 each, 1.2 s apart, the time
  includes 0.2 s for `logosctl`: with the default 25 went over Mix, median 0.42 s, 95 % within 0.82 s, worst 0.98 s; with
  the level `None` median 0.42 s, 95 % within 0.54 s, worst 0.62 s. Neither run showed the delays of 6 s and more that
  were measured earlier over 598 messages.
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
claim     = player signature over { world, public item_key, item_key signature over (world, treasure, player) }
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
- The organiser knows the answer. In the interim messaging path it also controls ordering and can censor.
- Spam: anyone can make keys and send claims. See the judge below.

### Organiser judge
`glassworks-chain judge <config.json>`. The rules are in `module/rust-lib/core/src/relay.rs` and do no I/O; `chain/src/judge.rs` joins them to the chain and `chain/src/mail.rs` to `delivery_module` through `logosctl`.

1. It reads every finalized block from `from_slot` and looks at every inscription, whatever its channel. A valid claim of this hunt counts once per (player, item key).
2. The order in the chain decides the place: for a treasure claim the rank among finders (1 is the first), for any other claim its number among all claims.
3. A signed `verdict` goes to the board topic only after the claim is final. Only a winning verdict carries the salt.
4. A claim message heard on the claims topic repeats the verdict if the claim is already on the chain, and does nothing else.

**The game pays and posts its claims itself**, so leave the `interim` block out. When a claim is final and no verdict has
come, the game sends the claim on the claims topic, first after a minute and then at doubling intervals. The judge answers
with the verdict again. With an `interim` block the judge also posts claims from messaging to a channel of the organiser,
at the organiser's cost. That was for games that could not post.

```
{
  "node": "http://127.0.0.1:18080",
  "from_slot": 123,
  "hunt": "game/hunt.json",
  "answer": "/outside/git/answer.json",
  "organiser_key": "/outside/git/organiser",
  "state": "/outside/git/state",
  "logosctl": ["/path/logosctl", "--config-dir", "/path/judge-session"],
  "delivery": {"mode": "Core", "preset": "logos.dev"},
  "interim": {"channel": "<32 random bytes, hex>", "channel_key": "/outside/git/channel", "funding": "<wallet key of the node, hex>"}
}
```
- Start a daemon with `delivery_module` installed first (`logosctl --config-dir <dir> daemon start --detach`).
- `answer`, `organiser_key` and `channel_key` must not be readable by other users. `tools/publish.sh` writes the first two.
- `from_slot` must lie before the hunt started and must not change between restarts.
- A restart reads the chain again, so places come out the same. The state folder holds the claims waiting to be posted (interim) and how many verdicts were sent without a gap. After a restart the judge sends every winning verdict and the last 1024 others once more, in case they were lost. The game ignores a verdict it already has.
- `glassworks-chain read <node> <hunt.json> <answer-file> <from-slot>` prints the finalized claims and their places.
- Interim posting keeps one post unmined at a time per wallet note (`unmined`), takes one claim per player in turn, and lets treasure claims go first. Limits on wrong claims are set in `limits`.

What it does not defend against:
- The organiser, who knows the answer and can lie in a verdict. A claim is public on the chain, so a lie shows once the salt is published.
- In interim mode, many made-up keys can use up the queue and the organiser's fees, and the organiser can drop claims.
- A chain reorganisation below the last irreversible block is assumed not to happen.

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
- Bodies: `chat {world,name,seq,text}`, `move {world,name,seq,p,yaw,anim}`, `leave {world,seq}`, `claim {world,key,proof}`, `verdict {world,hunt,player,key,found,place}`, `hunt {..}`.
- Messages over 4096 bytes are dropped. Names are cut to 24 characters and chat to 280, with control and bidi override characters removed.
- Each player's key is 32 random bytes in `instance_persistence_path/player.key`, mode 0600.

### Presence
- A move is sent at most once a second while moving and every 10 s while still. A peer vanishes after 30 s of silence or on `leave`.
- `seq` is the sender's millisecond clock, forced to increase. Older moves, historic moves and moves more than 120 s from the local clock are dropped. A clock more than two minutes wrong makes a player invisible.
- One token bucket (600 per 600 s, burst 20) covers moves and chat; moves leave 5 tokens for chat. 600 is the highest rate the `logos.test` relay registry grants, and equals one message a second. Claims and `leave` are not counted by the bucket.
- 1 Hz means the game must interpolate. Faster updates go straight between players on one local network, see below.
- A move that arrives after its sender's later `leave` is dropped, because delivery can be seconds late and out of order.
- At most 64 peers are kept. There is no anti-cheat for positions.

### Direct path on a local network
Code: `core/src/lan.rs` (packets, handshake, limits), `core/src/room.rs` (order, duplicates), `core/src/session.rs` (socket).

- Players on one local network send each other positions over UDP, one sample a packet, as often as the game tells the
  module (20 a second). Messaging goes on unchanged for chat, claims, players elsewhere, and as the fallback.
- No address is ever put into a message. A player announces itself by multicast to `239.255.71.87` and by broadcast, on
  the ports 47806 to 47813, with TTL 1, and only when the sending address is private or link-local. Each module takes the
  first free port of these, so eight can run on one machine. Everything else is unicast with TTL 1 to such
  an address, and packets from any other address are dropped unread. IPv4 only.
- Packet: `GWL1`, 8 bytes of world tag, the player key, a signature, a JSON frame, at most 1200 bytes. The signature covers
  the world and the frame under its own domain, so a packet is useless in another world or as a message.
- Each run of the module draws a random session number, and for every player it hears a random question. `hello {sid}`
  is the announcement. `greet {sid, ask, echo, seq}` carries the sender's question and repeats the one it was asked. A
  player is sent positions, and heard, only after a greeting that repeats the question put to it, with a growing `seq`,
  and only from the address that greeting came from. A player not heard for 30 s is forgotten and asked a new question, so
  a recording opens nothing later. A restarted player is asked again at its new address before the old one is given up.
- `pos {sid, seq, time, at, name, extra}` and `bye {sid, seq}`. `seq` must grow, so repeated and late packets are dropped.
- Limits: 80 packets a second from one address and 2000 in all before any signature is checked, 256 addresses, 64 players.
  A player not heard for 3 s is no longer sent to; the handshake repeats every second.
- Every sample has the sender's clock time in ms. A move message carries them as `times`, beside `path`, and the number of its
  first extra as `en`; older clients ignore both. The receiver keeps, for each player, the newest time it has shown and the
  numbers of the extras it has passed on, and drops what it has seen, whichever way it came. So the direct path is used while
  it works and messaging takes over by itself when it stops.
- An extra (stone, pane, agent trail) rides in three direct packets and in the next move message, and is shown once.
- The game gets `peer {id, name, path, times, seq, extra}`. `seq` grows with every message of a player. A game that says
  nothing gets a sample every 0.2 s, as before; `"feed": <ms>` in its `pos` asks for more, down to 20 ms. `link.gd` sends
  it when the crew has a `feed` value in seconds.
- `GLASSWORKS_LAN=off` turns the path off, `loopback` keeps it on this machine for tests.

Not defended: someone on the same local network learns which address plays under which key, can hold packets back, and
can flood until the limits make the players fall back to messaging. A firewall
that drops incoming UDP leaves only messaging. Everyone in the same world on the local network is found, also a test run
of somebody else: use `GLASSWORKS_LAN=loopback` or `tools/near.sh` for tests on a shared machine.

### Network (choice 3)
`logos.dev` by default, because it needs no RLN membership. It is the integration fleet and may break. `logos.test` needs memberships and funds, which need the user's approval.

### Module interface
`launch()`, `status()`, `quit()`. The module joins the network by itself and talks to the game over a local socket (`core/src/game.rs`, `core/src/session.rs`). Set `GLASSWORKS_DELIVERY_CONFIG` to a file with a `createNode` config to use another network.

## What was run: the judge
On 2026-12-25, one x86_64 machine without ADX, so node, chain client and the blockchain module host ran under `qemu-x86_64 -cpu max`. Local chains only; nothing was posted to a public chain.

| Case | Result |
|---|---|
| Chain inside the released `blockchain_module` 0.4.4. Claims posted by `glassworks-chain post`-style helpers from separate wallets, judge without `interim`, `kill -9` of the judge in between | verdicts to a second `delivery_module` host in chain order, two finders placed 1 and 2, salt only in their verdicts |
| Claims paid and posted by `tools/claim.py` (`post.rs`, `wallet_fund_tx`, `submit_signed_transaction`) on a chain inside `blockchain_module` 0.4.4: one wrong, two right | the judge read all three, verdicts over messaging in chain order, places 1 and 2 for the finders, salt only for them |
| Two `treasure_hunt` hosts with the real game, judge with `interim` on a 0.4.0 chain | both claims posted and judged; both HUDs showed the result, also after a restart of the game |
| The full hunt paid by the game (master `5b94ee6`): real game with `--run=pay`, `pay.rs`, `blockchain_module` 0.4.4, judge without `interim`; then a stand-in for the game for a second claim of the same item, a wrong claim, `kill -9` of the module with a claim in flight, a stopped node, and a node whose wallet is empty | the winner paid 1708 and was judged found, place 1; claiming it again cost nothing; wrong claims cost one fee each and were judged not the treasure; after the kill no second payment; three claims on the chain; without a node or money nothing was sent |
| The interim poster before the merge of the sealed answer: 37 claims in 3 s on a 0.4.0 node, one script alone | all final and announced after 1976 s, each once on the channel, the other host got all 37 verdicts, the treasure claim second |

Run by hand on a node inside `blockchain_module`: add `qemu-x86_64 -cpu max` around `usr/bin/logos_host` of an extracted logosctl AppImage if the CPU has no ADX.

Found in the full run, not fixed:
- `game/scripts/pay.gd` waits 150 s for finality, which the loaded test machine exceeded once (the claim became final later).
- A player with an empty wallet is told "Unknown wallet address." `Payer::pay` could say that the wallet has no money when the best balance is 0.

Not run: `logos.dev`, `logos.test` or RLN; two machines; Basecamp; a chain with a fork; a wallet with several notes; history from a Store node.

## What was run: the direct path
On 2026-12-25, one machine. Delay is the time from the sender's module taking a sample to the receiver's module handing it
to the game, both on one clock.

| Case | Result |
|---|---|
| `cargo test` in `core` | 119 pass, 7 need a chain and are skipped. The session tests use real UDP on loopback. |
| `tools/near.sh`: two processes in two network namespaces on a virtual cable, private addresses, found by multicast and broadcast, 20 samples a second for 20 s | 393 of 396 shown, the first after 0.15 s. Delay: median 1 ms, worst 3 ms. Gap between samples: median 51 ms, worst 52 ms. |
| The same with 5 ms delay and 10 % loss on the cable, 30 s | 534 and 532 of 595 shown. Delay: median 6 ms, worst 9 ms. Gap: 95 % within 101 ms, worst 202 ms. All 29 extras arrived, each shown once. |
| The same with public addresses | nobody found, no packet left either side |
| Two processes on loopback, 30 s | 586 of 595 shown. Delay: median 1 ms, worst 3 ms. |
| `tools/meet.sh test` with both paths, the stand-in for messaging delayed by 600 ms, on the graphics card of this machine | all checks pass; 28 and 30 samples came direct, none over the stand-in, 8 of its copies were dropped on each side |
| Two games without a window walking for 55 s (`--run=soak`), the stand-in delayed by 600 ms | each got 1030 samples direct, about 19 a second, and showed 265 (one every 0.2 s); none was taken from the slow path and 290 of its copies were dropped |
| `--run=drill`, `--run=tour` | pass |
| The module crate against the generated provider code of an earlier build | compiles |

Not run: two real machines, Wi-Fi, a firewall, Windows or macOS, the packaged module (`tools/net.sh`, no disk space for
the build), real messaging together with the direct path, a crew that asks for the fast feed.

The crew of today plays one sample every 0.2 s and speeds up only above 8 waiting samples. A model of its `walk` says:
fed 20 samples a second it would run 1.2 s behind and skip 8 of them a second, fed one every 0.2 s over the direct path
0.23 s behind, and over messaging as measured (median 0.61 s, 5 % at 6.1 s) 2.5 s behind. So the module thins the feed
until the crew asks for more with `feed` and uses `times`.

## Open
- Players without a node trust the verdicts of the organiser. A winning one must open the sealed answer, and anyone with the answer and a node can check the places with `glassworks-chain read`.
- The judge and `read` ask for 1000 slots at a time, from `from_slot` at every start. A long hunt needs a stored checkpoint.
- Current node master needs a channel to be configured before the first inscription. The interim poster does not do that.
- Release builds must use the `lgx-portable` output. Basecamp needs `delivery_module` and its RLN chain installed.

## Integration
- One module, `treasure_hunt`. `core/src/session.rs` connects the game to the network, saves finished work and sends the claims the player chooses. `core/src/game.rs` starts the game.
- Differences from the design above: a `move` carries a path of up to 16 samples `[x, y, z, yaw, state, speed]`, 0.2 s apart, sent every 1.4 s. The organiser signs `verdict {world,hunt,player,key,found,place}`, where `hunt` is the `treasure` value, on the topic `board-<world>`. For a treasure claim `place` is the rank among finders, so the first finder has place 1; for any other claim it is its number among all claims in the channel.
- The module lists `delivery_module` 0.4.2 in `dependencies`. Basecamp needs it and its RLN modules installed. They are in the public catalog.
- The delivery config is `logos.dev`, or the file named in `GLASSWORKS_DELIVERY_CONFIG`.
- `tools/net.sh` tests two hosts on a private two-node cluster. `tools/meet.sh test` tests the same without Logos.
- `tools/near.sh` runs two players in two network namespaces joined by a virtual cable and prints rate and delay of the
  direct path. `NET=203.0.113` gives them public addresses, and nothing may be sent then. `NETEM="delay 5ms loss 10%"`
  makes the cable worse. `MEET_MOVE_DELAY_MS=600 tools/meet.sh test` delays the moves of the stand-in for messaging.
- The organiser judge (`chain/`) reads claims from the chain and announces verdicts.
