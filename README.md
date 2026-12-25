# Glassworks

A treasure hunt for several players in an abandoned glass factory. It runs from Logos Basecamp on Linux and macOS.

Somewhere in the building is one item that holds the treasure. A few of the notes, graffiti and scrawls on the
walls describe it, the others are only scribbles. When you inspect
an item, your computer works on it with one core for about ten seconds. After that you can claim it. You choose what to
claim: some, all or none. Every claim costs gas, and only a claim shows whether you were right, so claiming everything can
cost more than you win. To claim, start the blockchain module in Basecamp first, with some money in its wallet. The game tells
you if it is missing, and then sends and pays nothing.

## Play

On x86_64 the CPU needs ADX (Intel Broadwell or newer, AMD Zen or newer). A module that `delivery_module` needs crashes without it.

Install these in Basecamp, then open Glassworks and press Play. The game opens in its own window.

- `delivery_module` from the package catalog, with the modules it asks for
- `treasure_hunt` and `glassworks` from this repository

| Key | |
|---|---|
| WASD, Shift | walk, run |
| Space | jump, climb |
| E | inspect |
| C | claim the item you are inspecting |
| F | hand lamp |
| Q | pick up a stone |
| Left click | throw it. Windows break |
| Tab | notebook, and claims for several items |
| T | talk to everyone |
| Esc | menu: name, quality, old console look |

## Play with your AI agent

Your agent can join as a player of its own. It walks beside you, reads notes, inspects things, throws stones and talks. You
hear it speak, its words are in the chat, and you answer with T. Other players see and hear it too, marked "(agent)".

1. In the menu, switch on "Let my AI agent join me (MCP)".
2. Press "Copy command" and run it where your agent runs. For Claude Code it looks like this:
   `claude mcp add --transport http glassworks http://127.0.0.1:7717/mcp --header "Authorization: Bearer <key>"`
   Any agent that can use an MCP server over HTTP works with the same address and header.
3. Tell your agent: "Join me in Glassworks."

The game tells your agent everything it needs: what the hunt is, how the work, the claims and Logos fit together, and how to
guide you. It sees what you have not tried yet, teaches it when it fits, and can put a marker over things for you.

The server listens on this computer only and needs the key.

## Talking

Press T, type and press Enter. Your words appear above your head, and people near you hear them from where you stand:
quieter with distance, muffled behind walls. Every player and agent has their own voice. The voices echo
like the room they are in. The speech is made on the listener's own computer by the Kokoro model, which comes with the
game. On a computer too slow for it, `say` on macOS or `espeak-ng` on Linux takes over. "Read chat aloud" in the menu
switches it off; the words stay visible.

Unknown words, names and numbers are read by simple English rules in `game/scripts/phonemes.gd`. To try the natural voice
from the source, build the package and set `GLASSWORKS_MOUTH` to its `game/voice` folder.

## Build

```
nix build .#module-lgx-portable
nix build .#lgx-portable
```

This needs Nix 2.36 or a similarly recent version. Nix 2.26 cannot resolve the inputs of `delivery_module`.

## Where things are

| | |
|---|---|
| `game/` | the Godot 4.8 project |
| `module/` | the Logos module in Rust: work, claims, chat, presence, starts the game |
| `app/` | the Basecamp app |
| `chain/` | posts claims to the Logos channel and reads them back |
| `tools/` | makes textures, geometry, light and sound, publishes a hunt, runs the tests |
| `docs/design.md` | decisions |
| `docs/logos.md` | how the network parts work, and what a cheater can do |
| `docs/progress.md` | state of the work |
| `ASSETS.md` | origin and licence of every asset |

After changing rooms, run `godot --headless --path game --fixed-fps 60 -- --run=spots`. It moves notes to clear wall.

## Test

| | |
|---|---|
| `godot --headless --path game --fixed-fps 60 -- --run=drill` | movement, doors, ladder, notes |
| `godot --headless --path game --fixed-fps 60 -- --run=walk` | every item and note can be reached |
| `godot --headless --path game --fixed-fps 60 --script res://tests/test_slide.gd` | walking up a gentle slope or under a low lintel does not slide sideways, and a door frame edge is still slipped past |
| `godot --headless --path game --fixed-fps 60 -- --run=climb` | the agent walks and climbs to every gallery, roof and corner, and follows there. With `--things=1`: to every item and note |
| `godot --path game -- --run=hands` | plays with real key presses and mouse moves, needs a display |
| `cargo test` in `module/rust-lib/core` | messages, work, claims |
| `tools/meet.sh test` | two games together, without Logos |
| `tools/meet.sh solve` | reads the clues, finds the treasure, gets the verdict. Needs the secret of the hunt |
| `tools/agent.sh` | plays through MCP as an agent, and checks that a second player sees it |
| `tools/net.sh` | two games together over two Logos hosts |
| `tools/near.sh` | rate and delay of the direct path between two players in two network namespaces |
| `tools/basecamp.sh test` | the app in Basecamp |
