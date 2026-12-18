# Enemies

Each enemy with its own mechanic is a script in `scripts/map/enemies/`,
registered in `Enemy.TYPES` (`scripts/map/enemy.gd`). Its settings live in
the map's `layout.json` under `"enemies"`.

All enemies share:

- **AI level** (0–20) = `ai_by_hour[hour]` + `night_bonus` × (night − 1).
  Every `move_interval` seconds the enemy rolls 1–20 and acts if the roll is
  ≤ its AI level.
- **Lights.** The flashlight (at a door or window) and a camera's light (on the
  monitor) count as "seeing" an enemy when it is inside the light's cone and
  nothing solid is in between: a wall, a shut decorative door, or a shut office
  door or window. The sliding glass door does not block light.

---

## The Dwarf (map 1, `"type": "dwarf"`)

A little guy in black-and-white striped clothes and a black baseball cap
with a white round logo. No face. About 0.95 m tall.

He starts **outside the sliding glass door** (backyard). When his roll
succeeds he picks one of two ways in:

### Way 1: climbing to the bathroom window

1. He walks to the wall and climbs. On **CAM 1-3** his legs show at the top of
   the sliding glass door.
2. On his next successful roll he reaches the office window.
3. At the window:
   - **Window shut for `window_block_time` (3 s) in a row**: he bangs on it and
     goes back outside (cycle reset). The window swings open again when you
     walk away, so you have to stay and hold it.
   - **Window open for `window_enter_time` (8 s, a little less at high AI)**:
     he climbs in and you die.

### Way 2: through the sliding door

He slides the glass door open a crack (visible on CAM 1-3) and comes in.
Then, at each place, one of two things happens:

| Where he is | Loud option | Quiet option |
| --- | --- | --- |
| Just inside the sliding door | **Runs** for the office | **Sneaks** to the kitchen (only visible with a light) |
| Kitchen | **Runs** for the office | **Sneaks** into the downstairs bathroom (its door closes behind him) |
| Downstairs bathroom | **Runs** for the office | **Sneaks** up to near the top of the stairs (`stairs_peek`), where he can see your door |
| Near the top of the stairs | | After his next successful roll he **creeps** to your door |

Just inside the sliding door he chooses right away. In the kitchen, the
bathroom and on the stairs he waits there until a roll succeeds.

- **Running** = loud footsteps you can hear from the office (3D sound, so you
  hear them come up the stairs). Close the door before he arrives.
- **Caught by a light while sneaking**, or while peeking from the stairs
  (flashlight from your door, or a camera light): he freezes for `stun_time`
  (0.5 s), then **runs** for your door.
- **At your door**: shut → he bangs on it and goes back outside (cycle reset);
  open → you die.
- When he resets, the sliding door closes and the bathroom door shuts again.
  An open sliding door or an open downstairs bathroom door means he is inside.

### Settings

```json
{ "id": "dwarf", "name": "The Dwarf", "type": "dwarf",
  "ai_by_hour": [3, 5, 7, 9, 11, 13], "night_bonus": 2, "move_interval": 5.0,
  "door": "office_door", "window": "office_window",
  "slide_door": "sliding_door", "bathroom_door": "wc_door",
  "spots": { "outside": "dwarf_outside", "slide": "dwarf_slide", "inside": "dwarf_inside",
             "wall": "dwarf_wall", "climb": "dwarf_climb", "window": "dwarf_window",
             "kitchen": "kitchen_hide", "bathroom": "wc_hide",
             "peek": "stairs_peek", "door": "office_door_out" },
  "climb_chance": 0.5, "run_chance": 0.5,
  "sneak_speed": 1.0, "rush_speed": 2.8, "climb_speed": 0.6, "stun_time": 0.5,
  "window_block_time": 3.0, "window_enter_time": 8.0, "slide_open": 0.45 }
```

- `climb_chance`: chance he picks the window over the sliding door.
- `run_chance`: chance he runs (loud) instead of sneaking, at each choice.
- `rush_speed` grows by 0.05 m/s per AI level.
- `spots` name the `points` he uses. Kitchen, bathroom, stairs and door are
  joined by the map's `nav` walkways, and that's how he finds his way
  between them.

---

## The Drunk (map 1, `"type": "drunk"`)

A heavy, bald man in a stained white tank top and dark jeans. No face.
A **camera enemy**: he only moves on while the monitor is *not* showing
his room (CAM 1-1, living room). Watching him freezes him, even in the dark;
you only need the light to see how far along he is.

| Phase | What you see on CAM 1-1 |
| --- | --- |
| Drinking | Sitting on the chair at the small round table, in front of the couch. Each step adds a bottle to the table (you may hear a faint clink). |
| Asleep (last warning) | After `bottles_to_sleep` (4) bottles he is passed out on the couch, snoring. |
| Running | His next step: he gets up and runs through the corridor and up the stairs to your door (loud footsteps). |

- Every `move_interval` seconds he rolls against his AI level, but only if
  CAM 1-1 is not on screen at that moment.
- **At your door**: shut → he bangs on it and everything resets (bottles
  gone, back on the chair); open → you die.
- Once he is running, watching no longer stops him. Close the door.

### Settings

```json
{ "id": "drunk", "name": "The Drunk", "type": "drunk",
  "ai_by_hour": [0, 2, 4, 6, 8, 10], "night_bonus": 2, "move_interval": 6.0,
  "door": "office_door", "watch_room": "living_room", "bottles_to_sleep": 4,
  "table": [3.8, 0.64, 1.9], "seat_height": 0.45, "couch_height": 0.5,
  "rush_speed": 3.0,
  "spots": { "chair": "drunk_chair", "couch": "drunk_couch",
             "wake": "drunk_wake", "door": "office_door_out" } }
```

- `watch_room`: the room whose camera freezes him.
- `table`: where the bottles go (top of the table). `couch`: his feet when
  lying down. `wake`: where he gets up from the couch to run.
- `rush_speed` grows by 0.05 m/s per AI level.
