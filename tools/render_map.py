#!/usr/bin/env python3
"""Draw a top-down SVG blueprint of a map layout, one panel per floor.

    python3 tools/render_map.py maps/map1/layout.json [out.svg]

Shows rooms, doorways (office doors red, windows/glass blue, decorative
doors brown), stairs, cameras, the office seat with its view cone, and
every enemy's route (numbered steps).
"""
import json
import math
import sys
from html import escape

SCALE = 48  # pixels per metre
GAP = 60    # pixels between floor panels
ENEMY_COLORS = ["#e0457b", "#3fb7e8", "#f2b134", "#7bd389", "#b07cf2", "#ff7a45"]


def to3(p, y=0.0):
    return (p[0], p[1], p[2]) if len(p) >= 3 else (p[0], y, p[1])


def stair_path(p):
    x, z = p.get("start", [0, 0])
    h = p.get("heading", 0)
    pts = [(x, z)]
    for seg in p.get("segments", []):
        if "straight" in seg:
            n = max(1, int(seg["straight"] / 0.1))
            for _ in range(n):
                x += math.sin(math.radians(h)) * seg["straight"] / n
                z -= math.cos(math.radians(h)) * seg["straight"] / n
                pts.append((x, z))
        elif "turn" in seg:
            r = seg.get("radius", 1.0)
            arc = abs(math.radians(seg["turn"])) * r
            n = max(1, int(arc / 0.1))
            for _ in range(n):
                dh = seg["turn"] / n
                mid = h + dh / 2
                x += math.sin(math.radians(mid)) * arc / n
                z -= math.cos(math.radians(mid)) * arc / n
                h += dh
                pts.append((x, z))
    return pts


def main():
    src = sys.argv[1] if len(sys.argv) > 1 else "maps/map1/layout.json"
    out = sys.argv[2] if len(sys.argv) > 2 else src.rsplit(".", 1)[0] + ".svg"
    L = json.load(open(src))
    wall_h = L.get("wall_height", 3.0)

    rooms = {r["id"]: r for r in L.get("rooms", [])}
    for r in rooms.values():
        r.setdefault("level", 1)
        r.setdefault("y", 0.0)
    levels = sorted({lv for r in rooms.values() for lv in r.get("levels", [r["level"]])})
    level_y = {}
    for r in rooms.values():
        level_y.setdefault(r["level"], r["y"])

    def level_of_y(y):
        best = levels[0]
        for lv in levels:
            if y >= level_y.get(lv, 0) - 0.3:
                best = lv
        return best

    xs = [v for r in rooms.values() for v in (r["rect"][0], r["rect"][0] + r["rect"][2])]
    zs = [v for r in rooms.values() for v in (r["rect"][1], r["rect"][1] + r["rect"][3])]
    minx, maxx, minz, maxz = min(xs) - 1.5, max(xs) + 1.5, min(zs) - 1.5, max(zs) + 1.5
    PW, PH = (maxx - minx) * SCALE, (maxz - minz) * SCALE
    n_enemies = len(L.get("enemies", []))
    W = PW * len(levels) + GAP * (len(levels) - 1) + 20
    H = PH + 60 + 22 * max(1, n_enemies)

    def px(x, z, lv):
        i = levels.index(lv) if lv in levels else 0
        return 10 + i * (PW + GAP) + (x - minx) * SCALE, 40 + (z - minz) * SCALE

    # Points (with floor level)
    points = {}
    for rid, r in rooms.items():
        x, z, w, d = r["rect"]
        points[rid] = (x + w / 2, z + d / 2, r["level"])
    for pid, p in L.get("points", {}).items():
        x, y, z = to3(p)
        points[pid] = (x, z, level_of_y(y))
    for op in L.get("openings", []):
        if "id" in op and op["rooms"][0] in rooms:
            lv = max(rooms[r]["level"] for r in op["rooms"] if r in rooms)
            points[op["id"]] = (op["pos"][0], op["pos"][1], lv)
    for p in L.get("props", []):
        if p.get("type") == "stairs":
            path = stair_path(p)
            base = p.get("y", 0.0)
            rise = p.get("rise", wall_h)
            for suffix, frac in (("_bottom", 0.0), ("_middle", 0.5), ("_top", 1.0)):
                x, z = path[min(len(path) - 1, int(frac * (len(path) - 1)))]
                points[p.get("name", "stairs") + suffix] = (x, z, level_of_y(base + rise * frac))

    s = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W:.0f}" height="{H:.0f}" '
         f'font-family="sans-serif" font-size="11">',
         '<rect width="100%" height="100%" fill="#14141a"/>',
         f'<text x="10" y="24" fill="#fff" font-size="18">{escape(L.get("name", src))}</text>']
    for lv in levels:
        a, b = px(minx, minz, lv)
        s.append(f'<rect x="{a}" y="{b}" width="{PW}" height="{PH}" fill="#191920" stroke="#333"/>')
        s.append(f'<text x="{a + PW - 8}" y="{b + 20}" fill="#888" font-size="16" text-anchor="end">Floor {lv}</text>')
        for gx in range(math.ceil(minx), math.floor(maxx) + 1):
            x1, y1 = px(gx, minz, lv)
            s.append(f'<line x1="{x1}" y1="{y1}" x2="{x1}" y2="{y1 + PH}" stroke="#ffffff0d"/>')
        for gz in range(math.ceil(minz), math.floor(maxz) + 1):
            x1, y1 = px(minx, gz, lv)
            s.append(f'<line x1="{x1}" y1="{y1}" x2="{x1 + PW}" y2="{y1}" stroke="#ffffff0d"/>')

    office_room = L.get("office", {}).get("room")
    for rid, r in sorted(rooms.items(), key=lambda kv: -kv[1]["rect"][2] * kv[1]["rect"][3]):
        x, z, w, d = r["rect"]
        for lv in r.get("levels", [r["level"]]):
            a, b = px(x, z, lv)
            fill = "#2b4a6f" if rid == office_room else ("#3a2a3a" if r.get("sound_only") else "#2a2a33")
            if lv != r["level"]:
                fill = "#1c1c22"
            s.append(f'<rect x="{a}" y="{b}" width="{w*SCALE}" height="{d*SCALE}" fill="{fill}" stroke="#c8c8d0" stroke-width="3"/>')
            label = r.get("name", rid) + ("  (sound only)" if r.get("sound_only") else "")
            if lv == r["level"]:
                s.append(f'<text x="{a + w*SCALE/2}" y="{b + 15}" fill="#c8c8d0" text-anchor="middle">{escape(label)}</text>')

    for p in L.get("props", []):
        if p.get("type") != "stairs":
            continue
        path = stair_path(p)
        lv = level_of_y(p.get("y", 0.0))
        d = " ".join("%.1f,%.1f" % px(x, z, lv) for x, z in path)
        s.append(f'<polyline points="{d}" fill="none" stroke="#8a7a66" stroke-width="{p.get("width", 1.0)*SCALE}" stroke-opacity="0.55"/>')
        s.append(f'<polyline points="{d}" fill="none" stroke="#e8d8c0" stroke-width="2" marker-end="url(#arrow)"/>')
        a, b = px(*path[0], lv)
        s.append(f'<text x="{a+4}" y="{b+4}" fill="#e8d8c0">UP</text>')
    s.insert(1, '<defs><marker id="arrow" markerWidth="10" markerHeight="10" refX="6" refY="3" orient="auto">'
                '<path d="M0,0 L6,3 L0,6 z" fill="#e8d8c0"/></marker></defs>')

    for op in L.get("openings", []):
        ids = [r for r in op["rooms"] if r in rooms]
        if not ids:
            continue
        ox, oz = op["pos"]
        width = op.get("width", 1.0)
        x, z, w, d = rooms[ids[0]]["rect"]
        lv = max(rooms[r]["level"] for r in ids)
        vertical = min(abs(ox - x), abs(ox - x - w)) < min(abs(oz - z), abs(oz - z - d))
        if vertical:
            a1, b1 = px(ox, oz - width / 2, lv); a2, b2 = px(ox, oz + width / 2, lv)
        else:
            a1, b1 = px(ox - width / 2, oz, lv); a2, b2 = px(ox + width / 2, oz, lv)
        color = "#ff3b30" if "door" in op else "#6fb6ff" if op.get("glass") else "#8a6a4a" if "leaf" in op else "#14141a"
        s.append(f'<line x1="{a1}" y1="{b1}" x2="{a2}" y2="{b2}" stroke="{color}" stroke-width="7"/>')
        if "door" in op:
            s.append(f'<text x="{(a1+a2)/2 + 10}" y="{(b1+b2)/2 - 8}" fill="#ff6b60">{escape(op.get("id",""))}</text>')

    for cam in L.get("cameras", []):
        x, y, z = to3(cam["pos"], 2.6)
        tx, _, tz = to3(cam["look_at"], 0.8)
        lv = rooms.get(cam.get("room"), {}).get("level", level_of_y(y - 2))
        a, b = px(x, z, lv)
        ang = math.atan2(tz - z, tx - x)
        for da in (-0.6, 0.6):
            s.append(f'<line x1="{a}" y1="{b}" x2="{a + 60*math.cos(ang+da)}" y2="{b + 60*math.sin(ang+da)}" stroke="#e6d200" stroke-width="2" opacity="0.8"/>')
        s.append(f'<rect x="{a-6}" y="{b-6}" width="12" height="12" fill="#e6d200"/>')
        s.append(f'<text x="{a+9}" y="{b-9}" fill="#e6d200">CAM {escape(str(cam.get("id","")))}</text>')

    office = L.get("office", {})
    if "seat" in office and office_room in rooms:
        sx, sz = office["seat"][0], office["seat"][-1]
        a, b = px(sx, sz, rooms[office_room]["level"])
        facing = math.radians(office.get("facing", 0))
        rng = math.radians(office.get("look_range", 70))
        for da in (-rng, rng):
            s.append(f'<line x1="{a}" y1="{b}" x2="{a + 50*math.sin(facing+da)}" y2="{b - 50*math.cos(facing+da)}" stroke="#4da3ff55" stroke-width="2"/>')
        s.append(f'<line x1="{a}" y1="{b}" x2="{a + 30*math.sin(facing)}" y2="{b - 30*math.cos(facing)}" stroke="#4da3ff" stroke-width="3"/>')
        s.append(f'<circle cx="{a}" cy="{b}" r="8" fill="#4da3ff"/><text x="{a}" y="{b+22}" fill="#4da3ff" text-anchor="middle">YOU</text>')

    # Enemy walkways ("nav"): thin dotted lines between linked points.
    for chain in L.get("nav", []):
        for n in range(len(chain) - 1):
            if chain[n] in points and chain[n + 1] in points:
                (x1, z1, l1), (x2, z2, l2) = points[chain[n]], points[chain[n + 1]]
                if l1 != l2:
                    continue # floor change (stairs): drawn by the staircase itself
                a1, b1 = px(x1, z1, l1); a2, b2 = px(x2, z2, l2)
                s.append(f'<line x1="{a1}" y1="{b1}" x2="{a2}" y2="{b2}" stroke="#9a9aa8" stroke-width="1.5" stroke-dasharray="2 4"/>')

    for i, e in enumerate(L.get("enemies", [])):
        col = ENEMY_COLORS[i % len(ENEMY_COLORS)]
        # Enemies with named spots (e.g. the Dwarf): mark and label each spot.
        for key, pid in e.get("spots", {}).items():
            if pid in points:
                x, z, lv = points[pid]
                a, b = px(x, z, lv)
                s.append(f'<rect x="{a-5}" y="{b-5}" width="10" height="10" fill="{col}"/>'
                         f'<text x="{a+8}" y="{b-6}" fill="{col}" font-size="10">{escape(key)}</text>')
        if "spots" in e and not e.get("route"):
            s.append(f'<text x="10" y="{H - 14 - 22*i}" fill="{col}" font-size="13">■ {escape(e.get("name", e.get("id","")))} '
                     f'({escape(e.get("type",""))}): {escape(", ".join(e["spots"].keys()))}</text>')
            continue
        route = [points[p] for p in e.get("route", []) if p in points]
        off = i * 0.2
        for n in range(len(route) - 1):
            (x1, z1, l1), (x2, z2, l2) = route[n], route[n + 1]
            a1, b1 = px(x1 + off, z1 + off, l1); a2, b2 = px(x2 + off, z2 + off, l2)
            dash = "6 4" if l1 == l2 else "2 6"
            s.append(f'<line x1="{a1}" y1="{b1}" x2="{a2}" y2="{b2}" stroke="{col}" stroke-width="2.5" stroke-dasharray="{dash}" opacity="0.85"/>')
        for n, (x, z, lv) in enumerate(route):
            a, b = px(x + off, z + off, lv)
            s.append(f'<circle cx="{a}" cy="{b}" r="8" fill="{col}"/><text x="{a}" y="{b+4}" fill="#000" text-anchor="middle" font-size="10">{n}</text>')
        s.append(f'<text x="10" y="{H - 14 - 22*i}" fill="{col}" font-size="13">● {escape(e.get("name", e.get("id","")))}: '
                 f'{escape(" → ".join(e.get("route", [])))}  (attacks via {escape(e.get("attack_door","-"))})</text>')

    s.append("</svg>")
    open(out, "w").write("\n".join(s))
    print("wrote", out)


if __name__ == "__main__":
    main()
