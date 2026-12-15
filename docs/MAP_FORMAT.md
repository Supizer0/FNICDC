# Map layout format (`maps/mapN/layout.json`)

You draw a map **top-down, in metres**. A 2D position is `[x, z]`: **x grows
east (right)** and **z grows south (down)**. A 3D position is `[x, y, z]`, with
y = height above the floor. One grid square in the preview is 1 m.

## Top level

| Key | Meaning |
| --- | --- |
| `name` | Shown in the HUD. |
| `wall_height`, `wall_thickness` | Default 3.0 / 0.2 m. |
| `ambient`, `fog` | Overall darkness (lower ambient = darker), fog density. |
| `rooms`, `openings`, `office`, `points`, `cameras`, `props`, `power`, `enemies` | See below. |

## rooms

```json
{ "id": "west_hall", "name": "West Hall", "rect": [-5, -6, 2, 10],
  "floor": "checker", "wall_color": "#55606e", "light": 0.15, "light_color": "#ffd9a8" }
```

- `rect` = `[x, z, width, depth]`; x, z is the north-west corner.
- Rooms that share a wall should touch exactly (one room's edge = the other's).
- `floor`: a colour, or `"checker"`. `light`: ceiling light brightness (0 = dark).

## openings (doorways)

```json
{ "id": "west_door", "rooms": ["office", "west_hall"], "pos": [-3, 1.3],
  "width": 1.4, "height": 2.4, "door": { "inside": "office" } }
```

- `pos` = the centre of the gap, on the wall between the two rooms.
- Add `"door"` to make a player-controlled door. Buttons and a hall light are
  placed automatically on the `inside` room's wall, on the side nearest the seat.
- The opening's `id` can also be used as a point in enemy routes.

## office

```json
{ "room": "office", "seat": [0, 3.6], "facing": 0, "look_range": 70, "eye_height": 1.45, "fov": 75 }
```

`facing` is a compass direction: 0 = north, 90 = east, 180 = south, 270 = west.
`look_range` = how far (in degrees) the player can turn each way.

## points

Named spots for enemies to stand: `"stage_left": [-1.5, 0.6, -16.4]` (a 3D
position, here standing on the stage) or `"west_door_out": [-4, 1.2]` (2D).
Every room is also a point (its centre), and so is every opening.

## cameras

```json
{ "id": "2A", "name": "West Hall", "room": "west_hall", "pos": [-4.4, 2.7, -5.6], "look_at": [-4, 0.4, 2] }
```

`room` decides which enemy movements cause a static burst on that camera.
The monitor's mini-map is drawn from your rooms automatically.

## props

Greybox placeholders until real models exist:

| type | keys |
| --- | --- |
| `box` | `pos`, `size [w, h, d]`, `color`, `rot` (degrees), `emission` |
| `cylinder` | `pos`, `radius`, `height`, `color` |
| `sphere` | `pos`, `radius`, `color` |
| `light` | `pos`, `energy`, `range`, `color`, `shadows` |
| `text` | `pos`, `text`, `font_size`, `color`, `rot` |

## power

`{ "enabled": true, "start": 100, "drain_per_usage": 0.1 }`: % lost per second
for each usage bar. Usage = 1 + each closed door, lit light and the monitor.
When power hits 0, doors open, lights die, and something comes for you.

## enemies

```json
{ "id": "rabbit", "name": "Placeholder Rabbit", "type": "roamer",
  "color": "#5b4a9e", "eye_color": "#ff3030", "height": 2.0,
  "route": ["stage_left", "backstage", "dining", "west_hall", "west_door_out"],
  "attack_door": "west_door", "retreat_to": 2,
  "ai_by_hour": [0, 3, 5, 7, 9, 11], "night_bonus": 2, "move_interval": 5.0 }
```

- Every `move_interval` seconds the enemy rolls 1–20. If the roll is ≤ its AI
  level, it takes the next step of its `route`.
- AI level = `ai_by_hour[hour]` (12 AM first) + `night_bonus` × (night − 1), capped at 20.
- At the last step it tries `attack_door`: closed → it goes back to route
  step `retreat_to`; open → jumpscare.
- `type` picks the behaviour script (see `Enemy.TYPES` in `scripts/map/enemy.gd`).
  New mechanics (vents, music boxes, enemies that only move when watched, ...)
  are new types.
