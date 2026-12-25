# Design

## The game inside Basecamp

Basecamp only accepts QML from an app, and limits it to QtQuick, QtQml, QtCore, `Qt.labs.folderlistmodel` and
`Qt.labs.qmlmodels`. Native QML plugins and network access are blocked. Three ways to show 3D were compared:

| Option | Result |
|---|---|
| Godot started by a core module, in its own window | works, tested end to end in Basecamp on Linux arm64 |
| Godot embedded in the view (libgodot) | not possible: the view may not load native code |
| Qt Quick 3D in the view | not possible: the import is refused |

So the project is two packages:

- `glassworks`: the app the user opens. A QML page with a Play button and a small C++ backend.
- `treasure_hunt`: the core module, in Rust with logos-rust-sdk. It starts the game, does the work on items, and
  sends claims, chat and presence. It is the only part that talks to other Logos modules.

The game is the official Godot release, shipped unmodified, plus one `.pck` with our content. The module starts it with
the port of a local socket and a random token in the environment. Messages are JSON lines. The game closes when the
module goes away, and the module stops the game when the app is closed.

## Light

The look depends on light, so light is computed offline by a path tracer and only looked up at run time.

- **Static surfaces** have two light maps: direct sun as a mask, and everything else (sky and bounced sun). They are kept
  apart so that a moving character can still cast a real shadow into a sun patch.
- **Air, plants, glass, items and characters** read three small volumes: sun visibility every 25 cm, and ambient light and
  its direction every metre. This gives light shafts that match the windows, backlit leaves, and characters that darken
  when they walk out of the sun.
- **Shadows:** the only real-time shadow map holds moving things. It is cheap, and lands only where the sun reaches.
- **Exposure** adapts when walking between the hall, the yard and the forest. There is one soft colour grade for all rooms:
  the user preferred it to a stronger one per room.
- **Leaf shadows** under trees are a trick: a map says where the crowns stand along the sun, and there a tiling pattern of
  leaf shapes is laid over the baked sun in two layers that drift against each other.

## Procedural and baked

Baking needs the geometry in advance, so there are two layers:

1. The building, its machines, plants and all items are generated from the world seed at build time, then baked.
2. The hunt is a small signed file, `game/hunt.json`: the texts of the notes, the settings of the work, and a sealed
   answer (a salted hash). It fixes which item is the treasure, but does not say which, and nobody can test a guess
   against it at home.

Every player has the same package, so everyone sees the same building. A new hunt needs a new `hunt.json`, made with
`tools/publish.sh`, and no new bake. A new building needs a new bake and a new release.
**This is a choice for the user to confirm.**

## Work, claims and cheating

- Inspecting an item starts Argon2 on one core: 32 MiB, 400 steps, about 10 s. The result is a signing key. Without it
  nobody can claim the item. The work does not show whether the item is the treasure.
- A claim is signed with that key over the player's own key and the sealed answer of this hunt, so another player cannot
  send the same bytes as theirs, and it counts in no other hunt. A player who did the same work can still copy the choice
  (`claim-review.md`, finding 2). Verdicts and the file of payments are tied to the hunt in the same way.
- **The player chooses what to claim: some, all or none.** Every claim costs gas. Someone who claims everything can lose
  more than the prize, so a good guess from the notes is worth money.
- The answer comes only after the claim: the organiser signs a verdict. A winning verdict opens the sealed answer from
  `hunt.json`, so every player can check that the treasure was fixed before the hunt.

What the design does not solve:

- **A program can do the work for all 217 items** without walking or reading, in about 40 minutes on one core at 11 s each.
  That alone gains nothing, because it still does not know which one to claim. Claiming one after the other until it wins
  takes 109 claims on average. So the prize should be well below 109 times the gas of a claim.
- **The notes come from tables in the source**, so a program can also solve the riddles and claim once. Gas does not stop
  that. Handwritten notes for a real hunt would.
- **Wrong claims help everybody.** They are public, so a player who worked on the same item learns for free that it is empty.
- **The organiser knows the answer** and could tell a friend. They could also answer "not the treasure" to a right claim.
  Publishing the salt when the hunt ends makes that visible.

### Who posts and pays

**Decided by the user: every player posts their own claims from the game, through `blockchain_module`, and pays the gas.**
There is no relay that posts for them.

Run on 2026-12-24 on a local chain inside the released `blockchain_module` 0.4.4 (`tools/chain.sh`, `tools/claim.py`): a
claim was paid with `wallet_fund_tx`, signed by our code, sent with `submit_signed_transaction`, in a block after 5 s, final
after 30 s and read back from the block. The fee was 1708 units. `tools/claim.py` does this from a script.

The game does it too since 2026-12-25 (`tools/pay.sh`, `module/rust-lib/core/src/pay.rs`). The module calls
`blockchain_module` by name, so the game also starts without it; then claims cannot be sent and the player is told why.

- The notebook and the item cards show the balance, what the last claim cost, and the limit of 10,000 per claim.
- The payment is saved before it is sent. After a restart the same transaction is sent again, never a second one.
- Claims are paid one after another, because each needs the change of the one before.
- A claim that was never paid goes back to "worked", so nothing is paid without the player choosing it.
- A claim is final only when its own inscription is in a final block. If someone else takes its channel first, the claim
  is paid again in a new channel once that is final, since the first transaction can then not be mined.
- The wallet with the highest balance in the player's node pays.

- The zone SDK is not needed. `module/rust-lib/core/src/post.rs` builds the transaction, checks that the wallet added only
  its fee and the change, and signs it.

Design, not built yet:

- Every claim opens a new channel, because only the keys of a channel may post to it. Its key is random and its id follows
  from the secret key, so nobody can take the id first. With one claim per channel there is no order to keep track of.
- Current node master needs a channel to be configured before the first post. When the module moves to such a node, the
  claim needs that extra step.
- Nobody needs a list of channels. A claim carries its own proof, so the organiser reads all inscriptions in the blocks and
  keeps the valid claims of this hunt. The order in the chain decides who was first.
- The game shows the balance and the fee before a claim, and a claim counts as sent only when it is final in the chain.
- The player needs `blockchain_module` with a synced node and funds. Without them the hunt can still be played, but nothing
  can be claimed.
- The organiser only reads, judges and signs verdicts.

**Not true yet:** today claims go out over messaging and cost nothing.
- **What still works for a cheater:** all note texts are in the public `hunt.json`, and the source says what they mean. A
  program can read them, work one item and win with one claim, without playing. Claim fees only stop blind guessing. So a
  prize worth more than one fee rewards cheating. Options are listed in `docs/gen.md`.

## Presence and chat

Both go over `delivery_module` as signed messages, never on chain. Movement is sampled five times a second and sent as one
bundle every 1.4 s, because the public network allows about one message a second. Other players are therefore shown
about two seconds late, but move smoothly.

## Speed

The haze is the most expensive part of a frame. There are three quality levels, and the game steps down by itself when it
runs below 32 frames per second.

## The agent

The game runs a small MCP server on 127.0.0.1, only when the switch in the menu is on. It needs a random key that is kept
in the user's Godot folder, and refuses web pages from other places. The agent gets a body of its own, finds its way on a
navigation map, and shares the notes, the work and the one processor core of its human. It is sent to the other players in
the messages of its human and is always marked "(agent)". Agents make solving easier, so a hunt with a prize would need a
rule about them.
