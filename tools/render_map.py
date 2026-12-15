#!/usr/bin/env python3
"""Draw a top-down SVG blueprint of a map layout.

    python3 tools/render_map.py maps/map1/layout.json [out.svg]

Shows rooms, doorways (office doors in red), cameras, named points, the
office seat with its facing, and every enemy's route.
"""
import json
import math
import sys
from html import escape

SCALE = 40  # pixels per metre
ENEMY_COLORS = ["#e0457b", "#3fb7e8", "#f2b134", "#7bd389", "#b07cf2", "#ff7a45"]


def to3(p, y=0.0):
    return (p[0], p[1], p[2]) if len(p) >= 3 else (p[0], y, p[1])


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "maps/map1/layout.json"
    out = sys.argv[2] if len(sys.argv) > 2 else src.rsplit(".", 1)[0] + ".svg"
    layout = json.load(open(src))

    rooms = {r["id"]: r for r in layout.get("rooms", [])}
    xs = [r["rect"][0] for r in rooms.values()] + [r["rect"][0] + r["rect"][2] for r in rooms.values()]
    zs = [r["rect"][1] for r in rooms.values()] + [r["rect"][1] + r["rect"][3] for r in rooms.values()]
    minx, maxx, minz, maxz = min(xs) - 2, max(xs) + 2, min(zs) - 2, max(zs) + 3
    W, H = (maxx - minx) * SCALE, (maxz - minz) * SCALE

    def px(x, z):
        return (x - minx) * SCALE, (z - minz) * SCALE

    points = {}
    for rid, r in rooms.items():
        x, z, w, d = r["rect"]
        points[rid] = (x + w / 2, z + d / 2)
    for pid, p in layout.get("points", {}).items():
        x, _, z = to3(p)
        points[pid] = (x, z)
    for op in layout.get("openings", []):
        if "id" in op:
            points[op["id"]] = tuple(op["pos"])

    s = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W:.0f}" height="{H:.0f}" '
         f'font-family="sans-serif" font-size="11">',
         f'<rect width="100%" height="100%" fill="#14141a"/>',
         f'<text x="10" y="20" fill="#fff" font-size="16">{escape(layout.get("name", src))}</text>']

    # 1 m grid
    for gx in range(math.floor(minx), math.ceil(maxx) + 1):
        a, _ = px(gx, 0)
        s.append(f'<line x1="{a}" y1="0" x2="{a}" y2="{H}" stroke="#ffffff10"/>')
    for gz in range(math.floor(minz), math.ceil(maxz) + 1):
        _, b = px(0, gz)
        s.append(f'<line x1="0" y1="{b}" x2="{W}" y2="{b}" stroke="#ffffff10"/>')

    office_room = layout.get("office", {}).get("room")
    for rid, r in rooms.items():
        x, z, w, d = r["rect"]
        a, b = px(x, z)
        fill = "#2b4a6f" if rid == office_room else "#2a2a33"
        s.append(f'<rect x="{a}" y="{b}" width="{w*SCALE}" height="{d*SCALE}" fill="{fill}" stroke="#c8c8d0" stroke-width="3"/>')
        cx, cz = px(x + w / 2, z + d / 2)
        s.append(f'<text x="{cx}" y="{b + 14}" fill="#c8c8d0" text-anchor="middle">{escape(r.get("name", rid))}</text>')

    for op in layout.get("openings", []):
        ox, oz = op["pos"]
        width = op.get("width", 1.4)
        room = rooms.get(op["rooms"][0])
        if not room:
            continue
        x, z, w, d = room["rect"]
        vertical = min(abs(ox - x), abs(ox - x - w)) < min(abs(oz - z), abs(oz - z - d))
        if vertical:
            a1, b1 = px(ox, oz - width / 2); a2, b2 = px(ox, oz + width / 2)
        else:
            a1, b1 = px(ox - width / 2, oz); a2, b2 = px(ox + width / 2, oz)
        color = "#ff3b30" if "door" in op else "#14141a"
        s.append(f'<line x1="{a1}" y1="{b1}" x2="{a2}" y2="{b2}" stroke="{color}" stroke-width="7"/>')
        if "door" in op:
            s.append(f'<text x="{(a1+a2)/2}" y="{(b1+b2)/2 - 8}" fill="#ff6b60" text-anchor="middle">{escape(op.get("id",""))}</text>')

    for i, e in enumerate(layout.get("enemies", [])):
        col = ENEMY_COLORS[i % len(ENEMY_COLORS)]
        route = [points[p] for p in e.get("route", []) if p in points]
        off = (i - 0.5) * 0.25
        pts = " ".join("%.1f,%.1f" % px(x + off, z + off) for x, z in route)
        s.append(f'<polyline points="{pts}" fill="none" stroke="{col}" stroke-width="2.5" stroke-dasharray="6 4" opacity="0.9"/>')
        for n, (x, z) in enumerate(route):
            a, b = px(x + off, z + off)
            s.append(f'<circle cx="{a}" cy="{b}" r="8" fill="{col}"/><text x="{a}" y="{b+4}" fill="#000" text-anchor="middle" font-size="10">{n}</text>')
        s.append(f'<text x="10" y="{H - 12 - 16*i}" fill="{col}" font-size="13">● {escape(e.get("name", e.get("id","")))}: '
                 f'{" → ".join(e.get("route", []))}  (attacks via {escape(e.get("attack_door","-"))})</text>')

    for cam in layout.get("cameras", []):
        x, _, z = to3(cam["pos"], 2.6)
        tx, _, tz = to3(cam["look_at"], 0.8)
        a, b = px(x, z)
        ang = math.atan2(tz - z, tx - x)
        tip = (a + 16 * math.cos(ang), b + 16 * math.sin(ang))
        s.append(f'<line x1="{a}" y1="{b}" x2="{tip[0]}" y2="{tip[1]}" stroke="#7CFC00" stroke-width="2"/>')
        s.append(f'<rect x="{a-6}" y="{b-6}" width="12" height="12" fill="#7CFC00"/>')
        s.append(f'<text x="{a+8}" y="{b-8}" fill="#7CFC00">CAM {escape(str(cam.get("id","")))}</text>')

    office = layout.get("office", {})
    if "seat" in office:
        sx, sz = office["seat"][0], office["seat"][-1]
        a, b = px(sx, sz)
        facing = math.radians(office.get("facing", 0))
        rng = math.radians(office.get("look_range", 70))
        for da in (-rng, rng):
            ang = facing + da
            s.append(f'<line x1="{a}" y1="{b}" x2="{a + 70*math.sin(ang)}" y2="{b - 70*math.cos(ang)}" stroke="#4da3ff55" stroke-width="2"/>')
        s.append(f'<line x1="{a}" y1="{b}" x2="{a + 40*math.sin(facing)}" y2="{b - 40*math.cos(facing)}" stroke="#4da3ff" stroke-width="3"/>')
        s.append(f'<circle cx="{a}" cy="{b}" r="9" fill="#4da3ff"/><text x="{a}" y="{b+24}" fill="#4da3ff" text-anchor="middle">YOU</text>')

    s.append("</svg>")
    open(out, "w").write("\n".join(s))
    print("wrote", out)


if __name__ == "__main__":
    main()
