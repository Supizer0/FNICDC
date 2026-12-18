# FNICDC

Co-op night-shift horror for **1–3 players**. Each guard sits in their **own
office on their own map**, facing **their own enemies**. The clock is shared,
so 6 AM arrives for everyone at the same moment. Guards talk to each other
over an in-game **walkie-talkie**.

Built with **[Godot 4.5](https://godotengine.org/download)** (free, open source).

## Running it

1. Install Godot 4.5 (standard build, not .NET).
2. Open Godot → **Import** → pick this folder's `project.godot`.
3. Press **F5** (play). Click **Host** and then **Start Night** to play solo.
   Or open `scenes/game.tscn` and press **F6** to drop straight into a night.

Multiplayer: one player clicks **Host**. The others type the host's IP address
and click **Join** (default port **7777**; over the internet the host has to
forward that UDP port or use a VPN such as Tailscale/ZeroTier). Each guard
picks **Map 1/2/3** in the lobby, then the host starts the night.

## Controls

| Input | Action |
| --- | --- |
| Mouse to screen edges | Look left/right in the office |
| Left click | Click the office door to run to it; at the door, click it to close/open |
| Hold F / right-click | Flashlight (at the door) or camera light (on the monitor) |
| S | Step back from the door to your seat |
| Space | Camera monitor up/down (from the seat) |
| Hold **V** | Talk on the walkie |
| Mouse wheel | Walkie volume (scroll to 0 = walkie off) |
| Middle click | Walkie on/off |
| Esc ×2 | Leave to menu |

## How it fits together

| Piece | File | Notes |
| --- | --- | --- |
| Lobby & session | `scripts/autoload/net.gd` | ENet. The host assigns map slots, starts the night and decides game over. |
| Shared clock | `scripts/autoload/night_clock.gd` | The host runs the clock and re-syncs clients every second; only the host can call 6 AM. |
| Walkie | `scripts/autoload/walkie.gd` | Push-to-talk mic → 16 kHz PCM → other players, played through a radio filter. Off = you hear nothing and can't talk. |
| One player's night | `scripts/game.gd` | Builds the map and wires up office, doors, cameras, power and enemies. |
| Map → 3D | `scripts/map/map_builder.gd` | Turns `maps/mapN/layout.json` into greybox rooms, doorways, lights and props. |
| Enemies | `scripts/map/enemy.gd`, `scripts/map/enemies/` | Default "roamer" AI plus one script per enemy with its own mechanics, described in [`docs/ENEMIES.md`](docs/ENEMIES.md). |

## Designing maps

Each slot has its own file: `maps/map1/layout.json`, `maps/map2/layout.json`,
`maps/map3/layout.json` (a missing map falls back to map1). The format is
described in [`docs/MAP_FORMAT.md`](docs/MAP_FORMAT.md).

Preview a layout top-down without opening Godot:

```bash
python3 tools/render_map.py maps/map1/layout.json docs/map1_house.svg
```

Map 1 is **The House**, a two-floor house whose office is the upstairs
bathroom. Its enemies so far: **The Dwarf** and **The Drunk** (see [`docs/ENEMIES.md`](docs/ENEMIES.md)).
The old placeholder pizzeria is kept in `maps/template/` as a reference.

## Tests

```bash
godot --headless --path . res://tests/smoke_test.tscn
```

This checks every map layout for mistakes, builds the game and plays a
sped-up night. `tests/dwarf_test.gd` plays through the Dwarf's
window, door, flashlight and camera-light cases, and `tests/drunk_test.gd` the
Drunk's bottles, watching and running. `tests/net_test.gd` runs a host and two clients to check the
shared clock.

## Exporting

When you export, add `*.json` under **Export → Resources → Filters to export
non-resource files**, so the map layouts are included in the build.
