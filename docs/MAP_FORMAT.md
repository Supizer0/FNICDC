# Map layout format (`maps/mapN/layout.json`)

You draw a map **top-down, in metres**. A 2D position is `[x, z]`: **x grows
east (right)** and **z grows south (down)**. A 3D position is `[x, y, z]`, with
y = height above the floor. One grid square in the preview is 1 m.

## Top level

| Key | Meaning |
| --- | --- |
| `name` | Shown in the HUD. |
| `wall_height`, `wall_thickness` | Default 3.0 / 0.2 m. |
| `ambient`, `fog`, `fog_color` | Overall darkness (0 = pitch black where no light reaches), fog density and colour. |
| `materials` | Named materials (textures/colours) that rooms and props can use. |
| `rooms`, `openings`, `office`, `points`, `cameras`, `props`, `power`, `enemies` | See below. |

## materials

```json
"materials": {
  "floor_tile": { "texture": "res://textures/floor_tile.png", "size": 1.2 },
  "wall_white": { "texture": "res://textures/wall_tile_white.png", "size": 0.8 },
  "glass":      { "color": "#a8c8e0", "opacity": 0.15 }
}
```

`size` = how many metres one copy of the texture covers. Optional: `color`
(tint), `roughness`, `metallic`, `emission`, `opacity`. Textures are projected
from world space, so they line up across walls and rooms.

## rooms

```json
{ "id": "bedroom", "name": "Bedroom", "level": 2, "y": 3, "rect": [0, 0, 7.6, 3.6],
  "floor": "floor_tile", "walls": "wall_beige", "ceiling": "ceiling", "light": 0.15 }
```

- `rect` = `[x, z, width, depth]`; x, z is the north-west corner.
- Rooms that share a wall should touch exactly (one room's edge = the other's).
- `floor`, `walls`, `ceiling`: a material name, a colour, or `"checker"`.
- `y` = floor elevation (0 = ground floor, 3 = first floor up with 3 m walls).
  `height` = wall height (a stairwell spanning two floors uses 6).
- `level` = which floor panel the room is drawn on (mini-map, blueprint);
  `levels: [1, 2]` shows it on several (stairwells).
- `light`: ceiling light brightness (0 = no light). `light_color`,
  `light_pos: [x, z]`, `light_y` (height above the floor) and `light_range`.
- `sound_only: true` = no camera; when an enemy enters or lingers there, the
  office hears it.
- A room may sit inside another (the WC inside the stairwell).

## openings (doorways)

```json
{ "id": "west_door", "rooms": ["office", "west_hall"], "pos": [-3, 1.3],
  "width": 1.4, "height": 2.4, "door": { "inside": "office" } }
```

- `pos` = the centre of the gap, on the wall between the two rooms.
- Add `"door"` to make a player-controlled door. Three styles:
  - `"style": "slab"` (default): a steel door with two wall buttons (door, hall
    light), placed on the `inside` room's wall on the side nearest the seat.
    Uses power while closed / lit.
  - `"style": "wood"`: a hinged wooden door, open by default. Clicking the
    doorway makes the guard run to it; there, clicking the door closes/opens
    it, holding F / right-click shines the flashlight, and S goes back.
    `"hold_to_close": true` (default) swings it open again when the guard
    leaves. `"material"` picks the wood, `"flip_hinge": true` moves the hinge
    to the other side.
  - `"style": "awning"`: a top-hinged window that tilts outward (put it on a
    one-room opening with a `sill`). Works like the wooden door: click it to
    run there, click again to close. `"open_degrees"` sets how far it tilts.
  - `"approach": [[x, z], ...]`: points the guard runs through to reach a
    wood/awning door (and back, in reverse), to walk around furniture.
- The opening's `id` can also be used as a point in enemy routes.
- With **one** room it's an opening to the outside: a window (`"sill": 0.9`),
  a front door, or a sliding door. `"glass": true` adds a pane and frame.
- `"leaf": "closed"` / `"open"` adds a decorative (non-player) door. Enemies
  can swing it (the Dwarf opens the downstairs bathroom door), and it blocks
  the view while shut.
- `"slide": "west"` (with `"glass": true`) makes the pane a sliding door that
  enemies can push open toward that side.
- The opening starts at the higher of the two rooms' floors, so a
  stairwell-to-upstairs-hallway opening is automatically on the upper floor.

## office

```json
{ "room": "office", "seat": [0, 3.6], "facing": 0, "look_range": 70, "eye_height": 1.45, "fov": 75 }
```

For wooden doors: `door_distance` (how far inside the door the guard stands,
default 0.6) and `standing_eye_height` (default 1.6).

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
Every camera has a light the player can hold on (F / right-click / the
monitor's LIGHT button); `light_range` and `light_angle` tune it.
The monitor's mini-map is drawn from your rooms automatically.

## props

Greybox placeholders until real models exist:

| type | keys |
| --- | --- |
| `box` | `pos`, `size [w, h, d]`, `color`, `rot` (degrees), `emission` |
| `cylinder` | `pos`, `radius` (`bottom_radius` for a cone), `height`, `color` |
| `sphere` | `pos`, `radius`, `color` |
| `light` | `pos`, `energy`, `range`, `color`, `shadows` |
| `text` | `pos`, `text`, `font_size`, `color`, `rot`, `pixel_size`, `outline` |
| `stairs` | see below |

Any box/cylinder/sphere can use `"material": "<name>"` instead of `color`.
Any prop also takes `"tilt"` (rotation around its own x axis, e.g. -90 lays
text flat) and `"scale": [x, y, z]`.

### stairs

Drawn like a turtle walking: start point, heading, then straight runs and turns.

```json
{ "name": "stairs", "type": "stairs", "material": "stairs", "start": [3.6, 4.1],
  "heading": 90, "width": 1.0, "rise": 3.0,
  "segments": [ { "straight": 2.0 }, { "turn": 180, "radius": 1.5 }, { "straight": 2.0 } ] }
```

`heading` is a compass direction; positive `turn` = clockwise. This creates
the points `stairs_bottom`, `stairs_middle` and `stairs_top` for enemy routes.

## nav (enemy walkways)

```json
"nav": [
  ["dwarf_inside", "corridor_back", "corridor_mid", "stairs_entry", "stairs_peek", "stairs_landing", "office_door_out"],
  ["corridor_back", "kitchen_door", "kitchen_hide"]
]
```

Each list is a chain of linked points (rooms, openings or `points`). Enemies
that path-find (like the Dwarf) walk between linked points in straight lines
and take the shortest way. A link between two points that both lie on a
staircase follows the steps. Walls are not checked, so link points that can
see each other.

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
  Enemies with their own mechanics are described in [ENEMIES.md](ENEMIES.md).
  New mechanics (vents, music boxes, enemies that only move when watched, ...)
  are new types.
