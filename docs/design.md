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
- `treasure_hunt`: the core module, in Rust with logos-rust-sdk. It starts the game, and will hold proof of work, the
  channel, chat and presence. It is the only part that talks to other Logos modules.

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
- **Exposure** adapts when walking between the hall and the yard.

## Procedural and baked

Baking needs the geometry in advance, so there are two layers:

1. The building (rooms, machines, plants) is generated from the world seed at build time, then baked.
2. Items, notes, graffiti hints, hashes and the treasure are chosen from the hunt seed at run time, and lit by the volumes.

Every player has the same package, so everyone sees the same building. A new hunt needs a new hunt seed, not a new build.
A new building needs a new bake and a new release. **This is a choice for the user to confirm.**
