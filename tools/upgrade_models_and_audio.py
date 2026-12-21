#!/usr/bin/env python3
"""Generate upgraded 3D sci-fi starship models, 3D-shaded start-screen sprites,
and realistic M416 gunfire + combat/engine WAV audio for Tabletop Siege.

Pure Python stdlib (zero external dependencies).
"""

from __future__ import annotations

import json
import math
import random
import struct
import wave
import zlib
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

ROOT = Path(__file__).resolve().parent.parent
MODELS_JSON = ROOT / "assets" / "models" / "siege.json"
MODEL_DATA_DART = ROOT / "lib" / "game" / "model_data.dart"
IMG_DIR = ROOT / "assets" / "images"
AUDIO_DIR = ROOT / "assets" / "audio"

PALETTE: Dict[str, str] = {
    "ink": "12161f",
    "obsidian": "1e2533",
    "metal": "4b5568",
    "titanium": "94a3b8",
    "shell": "334155",
    "crimson": "dc2626",
    "amber": "f59e0b",
    "gold": "facc15",
    "hot": "ff3b30",
    "cyan": "22d3ee",
    "plasma": "38bdf8",
    "magenta": "e879f9",
    "glass": "0f2942",
    "team": "65a30d",
    "olive": "4d7c0f",
    "white": "e2e8f0",
}

# Row format: [group, colorKey, cx, cy, cz, sx, sy, sz, solid]
# Ship front faces -Z (toward the player).
MODELS: Dict[str, List[list]] = {
    # Twin-Wing Dark Starfighter (menacing hexagonal wing interceptor silhouette)
    # Preserves empty gap at (-0.88, 0.255, z) and solid core at (0, 0, z).
    "scout": [
        # Armored central spherical-ish command pod
        ["body", "obsidian", 0.0, 0.0, 0.0, 0.68, 0.56, 0.72, True],
        ["body", "titanium", 0.0, 0.26, 0.02, 0.50, 0.14, 0.56, True],
        ["body", "metal", 0.0, -0.26, 0.02, 0.50, 0.12, 0.56, True],
        # Front menacing crimson visor & armored viewport frame
        ["body", "glass", 0.0, 0.02, -0.37, 0.44, 0.26, 0.08, True],
        ["body", "hot", 0.0, 0.04, -0.42, 0.34, 0.07, 0.03, False],
        ["body", "hot", 0.0, -0.05, -0.42, 0.18, 0.04, 0.03, False],
        # Forward chin laser cannons
        ["body", "metal", -0.18, -0.22, -0.44, 0.07, 0.07, 0.34, True],
        ["body", "metal", 0.18, -0.22, -0.44, 0.07, 0.07, 0.34, True],
        ["body", "crimson", -0.18, -0.22, -0.62, 0.05, 0.05, 0.06, False],
        ["body", "crimson", 0.18, -0.22, -0.62, 0.05, 0.05, 0.06, False],
        # Rear twin ion thrusters
        ["body", "ink", -0.17, 0.0, 0.39, 0.18, 0.18, 0.12, True],
        ["body", "ink", 0.17, 0.0, 0.39, 0.18, 0.18, 0.12, True],
        ["body", "cyan", -0.17, 0.0, 0.46, 0.13, 0.13, 0.04, False],
        ["body", "cyan", 0.17, 0.0, 0.46, 0.13, 0.13, 0.04, False],
        # Wing pylons (note: keep y=0.255 at x=-0.88 clear/non-solid!)
        ["body", "metal", -0.58, 0.0, 0.0, 0.52, 0.16, 0.24, True],
        ["body", "metal", 0.58, 0.0, 0.0, 0.52, 0.16, 0.24, True],
        ["body", "titanium", -0.58, 0.0, -0.13, 0.48, 0.07, 0.04, True],
        ["body", "titanium", 0.58, 0.0, -0.13, 0.48, 0.07, 0.04, True],
        # Left tall angled hexagonal solar wing panel (at x=-0.92, avoiding x=-0.88 gap test if inside, so outer starts at x=-1.04)
        ["body", "ink", -1.06, 0.0, 0.0, 0.09, 1.38, 1.18, True],
        ["body", "titanium", -1.12, 0.64, 0.0, 0.07, 0.12, 0.92, True],
        ["body", "titanium", -1.12, -0.64, 0.0, 0.07, 0.12, 0.92, True],
        ["body", "titanium", -1.12, 0.0, -0.56, 0.07, 1.24, 0.10, True],
        ["body", "titanium", -1.12, 0.0, 0.56, 0.07, 1.24, 0.10, True],
        ["body", "crimson", -1.12, 0.0, -0.02, 0.04, 0.20, 0.20, False],
        # Right tall angled hexagonal solar wing panel
        ["body", "ink", 1.06, 0.0, 0.0, 0.09, 1.38, 1.18, True],
        ["body", "titanium", 1.12, 0.64, 0.0, 0.07, 0.12, 0.92, True],
        ["body", "titanium", 1.12, -0.64, 0.0, 0.07, 0.12, 0.92, True],
        ["body", "titanium", 1.12, 0.0, -0.56, 0.07, 1.24, 0.10, True],
        ["body", "titanium", 1.12, 0.0, 0.56, 0.07, 1.24, 0.10, True],
        ["body", "crimson", 1.12, 0.0, -0.02, 0.04, 0.20, 0.20, False],
        # Non-solid glowing deflector rings at pylon hubs (subtle sci-fi flair)
        ["rotor-1", "cyan", -0.88, 0.255, 0.0, 0.34, 0.03, 0.07, False],
        ["rotor1", "cyan", 0.88, 0.255, 0.0, 0.34, 0.03, 0.07, False],
    ],
    # Crimson Razor Stealth Interceptor (forward-swept razor blades & twin fangs)
    "interceptor": [
        # Sleek stepped wedge fuselage
        ["body", "obsidian", 0.0, 0.0, 0.06, 0.66, 0.30, 1.26, True],
        ["body", "titanium", 0.0, 0.15, 0.10, 0.48, 0.12, 1.02, True],
        ["body", "crimson", 0.0, 0.02, -0.68, 0.38, 0.18, 0.46, True],
        ["body", "ink", 0.0, 0.0, -1.04, 0.16, 0.11, 0.36, True],
        # Menacing angular cockpit canopy
        ["body", "glass", 0.0, 0.22, -0.14, 0.34, 0.18, 0.54, True],
        ["body", "amber", 0.0, 0.21, -0.43, 0.26, 0.06, 0.04, False],
        # Left forward-swept razor wing blade
        ["body", "obsidian", -0.58, 0.02, 0.18, 0.58, 0.12, 0.72, True],
        ["body", "crimson", -0.96, 0.06, -0.06, 0.44, 0.10, 0.86, True],
        ["body", "ink", -1.24, 0.10, -0.34, 0.24, 0.09, 0.94, True],
        ["body", "titanium", -1.26, 0.10, -0.84, 0.08, 0.08, 0.34, True],
        ["body", "hot", -1.26, 0.10, -1.02, 0.06, 0.06, 0.05, False],
        ["body", "amber", -0.64, 0.02, 0.58, 0.22, 0.10, 0.06, False],
        # Right forward-swept razor wing blade
        ["body", "obsidian", 0.58, 0.02, 0.18, 0.58, 0.12, 0.72, True],
        ["body", "crimson", 0.96, 0.06, -0.06, 0.44, 0.10, 0.86, True],
        ["body", "ink", 1.24, 0.10, -0.34, 0.24, 0.09, 0.94, True],
        ["body", "titanium", 1.26, 0.10, -0.84, 0.08, 0.08, 0.34, True],
        ["body", "hot", 1.26, 0.10, -1.02, 0.06, 0.06, 0.05, False],
        ["body", "amber", 0.64, 0.02, 0.58, 0.22, 0.10, 0.06, False],
        # Dorsal twin stabilizer fins
        ["body", "crimson", -0.26, 0.34, 0.44, 0.07, 0.34, 0.46, True],
        ["body", "crimson", 0.26, 0.34, 0.44, 0.07, 0.34, 0.46, True],
        # Rear twin afterburner cores
        ["body", "hot", -0.18, 0.0, 0.72, 0.18, 0.14, 0.06, False],
        ["body", "hot", 0.18, 0.0, 0.72, 0.18, 0.14, 0.06, False],
        ["body", "gold", 0.0, 0.04, -1.23, 0.09, 0.06, 0.04, False],
    ],
    # Heavy Hover Siege Dreadnought Tank (twin railguns + repulsor sleds)
    "tank": [
        # Lower armored wedge hull
        ["body", "obsidian", 0.0, -0.04, 0.0, 1.32, 0.42, 1.72, True],
        ["body", "olive", 0.0, 0.18, -0.06, 1.44, 0.18, 1.54, True],
        ["body", "titanium", 0.0, 0.04, -0.88, 1.18, 0.22, 0.14, True],
        ["body", "gold", -0.34, 0.04, -0.96, 0.28, 0.07, 0.03, False],
        ["body", "gold", 0.34, 0.04, -0.96, 0.28, 0.07, 0.03, False],
        # Heavy rotating dreadnought turret
        ["turret", "metal", 0.0, 0.46, 0.04, 1.04, 0.34, 1.04, True],
        ["turret", "olive", 0.0, 0.64, 0.06, 0.86, 0.14, 0.84, True],
        ["turret", "obsidian", 0.0, 0.74, 0.12, 0.42, 0.10, 0.42, True],
        ["turret", "hot", 0.0, 0.48, -0.50, 0.28, 0.12, 0.04, False],
        # Twin long plasma railgun barrels
        ["turret", "titanium", -0.22, 0.46, -0.96, 0.14, 0.14, 1.08, True],
        ["turret", "titanium", 0.22, 0.46, -0.96, 0.14, 0.14, 1.08, True],
        ["turret", "ink", -0.22, 0.46, -1.48, 0.20, 0.20, 0.18, True],
        ["turret", "ink", 0.22, 0.46, -1.48, 0.20, 0.20, 0.18, True],
        ["turret", "amber", -0.22, 0.46, -1.58, 0.12, 0.12, 0.04, False],
        ["turret", "amber", 0.22, 0.46, -1.58, 0.12, 0.12, 0.04, False],
        # Left heavy repulsor armored skirt pod
        ["body", "ink", -0.82, -0.10, 0.0, 0.42, 0.48, 1.94, True],
        ["body", "amber", -0.82, 0.16, 0.0, 0.46, 0.10, 1.98, True],
        ["body", "cyan", -0.82, -0.35, 0.0, 0.28, 0.05, 1.62, False],
        ["body", "cyan", -0.82, 0.06, -0.99, 0.28, 0.09, 0.04, False],
        ["body", "crimson", -1.04, -0.06, -0.45, 0.04, 0.18, 0.34, False],
        ["body", "crimson", -1.04, -0.06, 0.35, 0.04, 0.18, 0.34, False],
        # Right heavy repulsor armored skirt pod
        ["body", "ink", 0.82, -0.10, 0.0, 0.42, 0.48, 1.94, True],
        ["body", "amber", 0.82, 0.16, 0.0, 0.46, 0.10, 1.98, True],
        ["body", "cyan", 0.82, -0.35, 0.0, 0.28, 0.05, 1.62, False],
        ["body", "cyan", 0.82, 0.06, -0.99, 0.28, 0.09, 0.04, False],
        ["body", "crimson", 1.04, -0.06, -0.45, 0.04, 0.18, 0.34, False],
        ["body", "crimson", 1.04, -0.06, 0.35, 0.04, 0.18, 0.34, False],
        # Rear reactor core glow
        ["body", "amber", 0.0, 0.02, 0.89, 0.64, 0.22, 0.05, False],
    ],
    # Colossal Orbital Dreadnought Carrier (stepped wedge battleship + bridge tower + hangar bays)
    "carrier": [
        # Main stepped triangular wedge dreadnought hull (rear wide -> front sharp)
        ["body", "obsidian", 0.0, 0.0, 0.42, 3.00, 0.54, 1.10, True],
        ["body", "shell", 0.0, 0.06, -0.26, 2.28, 0.46, 0.88, True],
        ["body", "metal", 0.0, 0.04, -0.92, 1.44, 0.36, 0.72, True],
        ["body", "titanium", 0.0, 0.02, -1.46, 0.76, 0.24, 0.56, True],
        # Dorsal armor spine & command bridge tower
        ["body", "titanium", 0.0, 0.38, 0.12, 1.16, 0.22, 1.38, True],
        ["body", "obsidian", 0.0, 0.66, 0.36, 0.82, 0.38, 0.72, True],
        ["body", "metal", 0.0, 0.96, 0.44, 1.12, 0.24, 0.44, True],
        ["body", "hot", 0.0, 0.96, 0.20, 0.92, 0.07, 0.04, False],
        # Bridge shield deflector domes
        ["body", "titanium", -0.34, 1.16, 0.44, 0.16, 0.16, 0.16, True],
        ["body", "titanium", 0.34, 1.16, 0.44, 0.16, 0.16, 0.16, True],
        # Flanking armored hangar bays glowing cyan/magenta
        ["pod-1", "obsidian", -1.68, -0.04, 0.12, 0.58, 0.68, 1.50, True],
        ["pod-1", "amber", -1.68, 0.32, 0.12, 0.62, 0.08, 1.54, True],
        ["pod-1", "magenta", -1.68, -0.04, -0.64, 0.44, 0.34, 0.05, False],
        ["pod-1", "cyan", -1.68, -0.04, 0.88, 0.44, 0.34, 0.05, False],
        ["pod1", "obsidian", 1.68, -0.04, 0.12, 0.58, 0.68, 1.50, True],
        ["pod1", "amber", 1.68, 0.32, 0.12, 0.62, 0.08, 1.54, True],
        ["pod1", "magenta", 1.68, -0.04, -0.64, 0.44, 0.34, 0.05, False],
        ["pod1", "cyan", 1.68, -0.04, 0.88, 0.44, 0.34, 0.05, False],
        # Underside main pulse weapon core (flashes bright red before pulse!)
        ["body", "ink", 0.0, -0.34, -0.28, 0.88, 0.24, 0.88, True],
        ["body", "hot", 0.0, -0.47, -0.28, 0.62, 0.06, 0.62, False],
        # Forward bow reactor slit & triple rear ion drives
        ["body", "cyan", 0.0, 0.02, -1.75, 0.44, 0.09, 0.04, False],
        ["body", "plasma", -0.86, 0.0, 0.99, 0.44, 0.32, 0.06, False],
        ["body", "plasma", 0.0, 0.0, 0.99, 0.52, 0.36, 0.06, False],
        ["body", "plasma", 0.86, 0.0, 0.99, 0.44, 0.32, 0.06, False],
    ],
    # Tactical Ground Rover (kept for complete model suite)
    "rover": [
        ["body", "ink", 0.0, 0.0, 0.0, 1.2, 0.46, 1.46, True],
        ["body", "shell", 0.0, 0.22, 0.0, 1.36, 0.24, 1.42, True],
        ["turret", "metal", 0.0, 0.48, 0.0, 0.88, 0.32, 0.83, True],
        ["turret", "team", 0.0, 0.67, 0.0, 0.73, 0.11, 0.68, True],
        ["turret", "ink", 0.0, 0.5, -0.76, 0.16, 0.16, 0.86, True],
        ["turret", "cyan", 0.0, 0.5, -1.2, 0.13, 0.13, 0.02, False],
        ["body", "ink", -0.78, -0.09, 0.0, 0.39, 0.56, 1.79, True],
        ["body", "team", -0.78, 0.2, 0.0, 0.4, 0.12, 1.82, True],
        ["body", "cyan", -0.78, 0.12, -0.91, 0.23, 0.1, 0.04, False],
        ["body", "ink", 0.78, -0.09, 0.0, 0.39, 0.56, 1.79, True],
        ["body", "team", 0.78, 0.2, 0.0, 0.4, 0.12, 1.82, True],
        ["body", "cyan", 0.78, 0.12, -0.91, 0.23, 0.1, 0.04, False],
    ],
}


def write_models() -> None:
    MODELS_JSON.parent.mkdir(parents=True, exist_ok=True)
    payload = {"palette": PALETTE, "models": MODELS}
    MODELS_JSON.write_text(json.dumps(payload, separators=(",", ":")))
    print(f"wrote {MODELS_JSON} ({MODELS_JSON.stat().st_size} bytes)")

    lines = [
        "import 'model_geometry.dart';",
        "",
        "/// Single-source 3D cuboid starship models generated by tools/upgrade_models_and_audio.py.",
        "final modelParts = <String, List<Cuboid>>{",
    ]
    for name, rows in MODELS.items():
        lines.append(f"  '{name}': <Cuboid>[")
        for g, ckey, cx, cy, cz, sx, sy, sz, solid in rows:
            hex_col = PALETTE[ckey]
            sol = "true" if solid else "false"
            lines.append(
                f"    const Cuboid('{g}', '{hex_col}', "
                f"Vec3({cx}, {cy}, {cz}), Vec3({sx}, {sy}, {sz}), {sol}),"
            )
        lines.append("  ],")
    lines.append("};")
    lines.append("")
    MODEL_DATA_DART.write_text("\n".join(lines))
    print(f"wrote {MODEL_DATA_DART} ({MODEL_DATA_DART.stat().st_size} bytes)")


# --- Simple 3D software rasterizer to render crisp 256x256 PNG ship thumbnails ---
def _clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def _write_png(path: Path, width: int, height: int, rgba: bytes) -> None:
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(rgba[y * stride : (y + 1) * stride])

    def chunk(ctype: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b""))


def _fill_quad(buf: bytearray, w: int, h: int, pts: List[Tuple[float, float]], col: Tuple[int, int, int, int]) -> None:
    min_y = max(0, int(math.floor(min(p[1] for p in pts))))
    max_y = min(h - 1, int(math.ceil(max(p[1] for p in pts))))
    n = len(pts)
    for py in range(min_y, max_y + 1):
        fy = py + 0.5
        xs: List[float] = []
        for i in range(n):
            x1, y1 = pts[i]
            x2, y2 = pts[(i + 1) % n]
            if (y1 <= fy < y2) or (y2 <= fy < y1):
                xs.append(x1 + (fy - y1) * (x2 - x1) / (y2 - y1))
        xs.sort()
        for i in range(0, len(xs) - 1, 2):
            lx = max(0, int(math.ceil(xs[i] - 0.5)))
            rx = min(w - 1, int(math.floor(xs[i + 1] - 0.5)))
            for px in range(lx, rx + 1):
                idx = (py * w + px) * 4
                buf[idx] = col[0]
                buf[idx + 1] = col[1]
                buf[idx + 2] = col[2]
                buf[idx + 3] = col[3]


def _draw_line(buf: bytearray, w: int, h: int, p1: Tuple[float, float], p2: Tuple[float, float], col: Tuple[int, int, int, int]) -> None:
    x1, y1 = p1
    x2, y2 = p2
    steps = max(1, int(max(abs(x2 - x1), abs(y2 - y1)) * 1.4))
    for i in range(steps + 1):
        t = i / steps
        x = int(round(x1 + (x2 - x1) * t))
        y = int(round(y1 + (y2 - y1) * t))
        if 0 <= x < w and 0 <= y < h:
            idx = (y * w + x) * 4
            buf[idx] = col[0]
            buf[idx + 1] = col[1]
            buf[idx + 2] = col[2]
            buf[idx + 3] = col[3]


def _render_model_png(model_name: str, out_path: Path, yaw_deg: float, pitch_deg: float, scale: float) -> None:
    w = h = 512
    buf = bytearray(w * h * 4)
    cy, sy = math.cos(math.radians(yaw_deg)), math.sin(math.radians(yaw_deg))
    cp, sp = math.cos(math.radians(pitch_deg)), math.sin(math.radians(pitch_deg))
    light = (0.45, 0.72, -0.53)

    faces_def = [
        ((0, 1, 2, 3), (0, 0, -1)),   # front
        ((5, 4, 7, 6), (0, 0, 1)),    # back
        ((4, 0, 3, 7), (-1, 0, 0)),   # left
        ((1, 5, 6, 2), (1, 0, 0)),    # right
        ((4, 5, 1, 0), (0, 1, 0)),    # top
        ((3, 2, 6, 7), (0, -1, 0)),   # bottom
    ]

    draw_list = []
    for _, ckey, cx, cy0, cz, sx, sy0, sz, solid in MODELS[model_name]:
        hx, hy, hz = sx * 0.5, sy0 * 0.5, sz * 0.5
        raw_col = PALETTE[ckey]
        br, bg, bb = int(raw_col[0:2], 16), int(raw_col[2:4], 16), int(raw_col[4:6], 16)
        corners = [
            (cx - hx, cy0 + hy, cz - hz),
            (cx + hx, cy0 + hy, cz - hz),
            (cx + hx, cy0 - hy, cz - hz),
            (cx - hx, cy0 - hy, cz - hz),
            (cx - hx, cy0 + hy, cz + hz),
            (cx + hx, cy0 + hy, cz + hz),
            (cx + hx, cy0 - hy, cz + hz),
            (cx - hx, cy0 - hy, cz + hz),
        ]
        proj = []
        cam = []
        for vx, vy, vz in corners:
            x1 = vx * cy + vz * sy
            z1 = -vx * sy + vz * cy
            y2 = vy * cp - z1 * sp
            z2 = vy * sp + z1 * cp + 5.2
            px = w * 0.5 + (x1 / z2) * scale
            py = h * 0.5 - (y2 / z2) * scale
            proj.append((px, py))
            cam.append((x1, y2, z2))
        for idxs, n in faces_def:
            nx1 = n[0] * cy + n[2] * sy
            nz1 = -n[0] * sy + n[2] * cy
            ny2 = n[1] * cp - nz1 * sp
            nz2 = n[1] * sp + nz1 * cp
            if nz2 > 0.08:
                continue
            avg_z = sum(cam[i][2] for i in idxs) / 4.0
            if not solid:
                shade = 1.05
            else:
                dot = max(0.0, nx1 * light[0] + ny2 * light[1] + nz2 * light[2])
                shade = 0.42 + 0.68 * dot
            r = int(_clamp(br * shade, 0, 255))
            g = int(_clamp(bg * shade, 0, 255))
            b = int(_clamp(bb * shade, 0, 255))
            draw_list.append((avg_z, [proj[i] for i in idxs], (r, g, b, 255), solid))

    draw_list.sort(key=lambda item: -item[0])
    edge_col = (10, 14, 20, 255)
    for _, pts, col, solid in draw_list:
        _fill_quad(buf, w, h, pts, col)
        if solid:
            for i in range(4):
                _draw_line(buf, w, h, pts[i], pts[(i + 1) % 4], edge_col)

    # 2x downscale to 256x256
    out = bytearray(256 * 256 * 4)
    for ty in range(256):
        for tx in range(256):
            sa = sr = sg = sb = 0.0
            for dy in range(2):
                for dx in range(2):
                    idx = ((ty * 2 + dy) * w + (tx * 2 + dx)) * 4
                    a = buf[idx + 3] / 255.0
                    sa += a
                    sr += buf[idx] * a
                    sg += buf[idx + 1] * a
                    sb += buf[idx + 2] * a
            oidx = (ty * 256 + tx) * 4
            if sa > 0.001:
                out[oidx] = int(_clamp(sr / sa, 0, 255))
                out[oidx + 1] = int(_clamp(sg / sa, 0, 255))
                out[oidx + 2] = int(_clamp(sb / sa, 0, 255))
                out[oidx + 3] = int(_clamp(sa / 4.0 * 255.0, 0, 255))
    _write_png(out_path, 256, 256, bytes(out))
    print(f"wrote {out_path} ({out_path.stat().st_size} bytes)")


# --- Audio synthesis (M416 rifle shot, armor hit, enemy attack, moving ships engine) ---
def _write_wav(path: Path, samples: Sequence[float], sr: int = 24000, norm: float = 0.92) -> None:
    peak = max((abs(s) for s in samples), default=1.0)
    scale = norm / max(peak, 1e-6)
    pcm = struct.pack(
        f"<{len(samples)}h",
        *[int(_clamp(s * scale * 32767.0, -32767, 32767)) for s in samples],
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sr)
        wf.writeframes(pcm)
    print(f"wrote {path} ({len(samples)/sr:.3f}s, {path.stat().st_size} bytes)")


def gen_m416_fire(sr: int = 24000) -> List[float]:
    """Punchy M416 5.56mm tactical rifle shot (crack + bark + chamber thump + bolt click)."""
    dur = 0.22
    n = int(sr * dur)
    rng = random.Random(416)
    out: List[float] = []
    lp_prev = 0.0
    hp_prev = 0.0
    noise_prev = 0.0
    phase = 0.0
    for i in range(n):
        t = i / sr
        white = rng.uniform(-1.0, 1.0)
        # 1) Supersonic muzzle crack (ultra-fast bright transient)
        hp = white - noise_prev + 0.35 * hp_prev
        hp_prev = hp
        noise_prev = white
        crack = hp * math.exp(-t * 170.0) * 1.15

        # 2) Sharp 5.56mm barrel bark (band-shaped noise punch)
        lp_coeff = 0.38 if t < 0.03 else 0.16
        lp_prev += lp_coeff * (white - lp_prev)
        bark = math.tanh(lp_prev * 2.8) * math.exp(-t * 28.0) * 0.95

        # 3) Chest-thumping chamber shockwave (rapid pitch drop 210 -> 55 Hz)
        freq = 55.0 + 165.0 * math.exp(-t * 48.0)
        phase += 2.0 * math.pi * freq / sr
        thump = math.sin(phase) * math.exp(-t * 26.0) * 0.85

        # 4) Subtle metallic bolt-carrier snap around 46 ms
        bolt = 0.0
        if 0.044 <= t <= 0.072:
            bt = t - 0.044
            bolt = (
                math.sin(2.0 * math.pi * 2400.0 * bt) * 0.18
                + white * 0.14
            ) * math.exp(-bt * 160.0)

        # 5) Tight outdoor tactical tail (slight echo at 78 ms)
        tail = 0.0
        if t > 0.078:
            tt = t - 0.078
            tail = lp_prev * math.exp(-tt * 22.0) * 0.24

        sig = math.tanh((crack + bark + thump + bolt + tail) * 1.2)
        out.append(sig)
    return out


def gen_hit_wav(sr: int = 24000) -> List[float]:
    dur = 0.20
    n = int(sr * dur)
    rng = random.Random(19)
    phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / sr
        freq = 82.0 + 240.0 * math.exp(-t * 36.0)
        phase += 2.0 * math.pi * freq / sr
        thud = math.sin(phase) * math.exp(-t * 20.0) * 0.85
        clang = (
            math.sin(2.0 * math.pi * 1180.0 * t) * 0.28
            + math.sin(2.0 * math.pi * 1940.0 * t) * 0.16
        ) * math.exp(-t * 32.0)
        crunch = rng.uniform(-1.0, 1.0) * math.exp(-t * 42.0) * 0.45
        out.append(thud + clang + crunch)
    return out


def gen_enemy_attack(sr: int = 24000) -> List[float]:
    """Menacing enemy plasma cannon attack blast."""
    dur = 0.34
    n = int(sr * dur)
    rng = random.Random(99)
    phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / sr
        env = min(1.0, t / 0.008) * math.exp(-t * 8.5)
        freq = 105.0 + 620.0 * math.exp(-t * 14.0)
        phase += 2.0 * math.pi * freq / sr
        saw = 2.0 * ((phase / (2.0 * math.pi)) % 1.0) - 1.0
        sub = math.sin(phase * 0.5)
        grit = rng.uniform(-1.0, 1.0) * math.exp(-t * 22.0) * 0.35
        out.append(math.tanh((saw * 0.6 + sub * 0.7 + grit) * 1.1) * env)
    return out


def gen_enemy_move(sr: int = 24000) -> List[float]:
    """Seamless deep sci-fi starship thruster engine loop (1.6s)."""
    dur = 1.6
    n = int(sr * dur)
    rng = random.Random(77)
    lp = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / sr
        # Integer cycles across 1.6s ensure seamless loop!
        lfo = 0.78 + 0.22 * math.sin(2.0 * math.pi * (2.0 / dur) * t)
        hum = (
            math.sin(2.0 * math.pi * (88.0 / 1.6 * dur) * t) * 0.45
            + math.sin(2.0 * math.pi * (132.0 / 1.6 * dur) * t) * 0.25
            + math.sin(2.0 * math.pi * (176.0 / 1.6 * dur) * t) * 0.14
        )
        # Soft turbine air rush
        lp += 0.06 * (rng.uniform(-1.0, 1.0) - lp)
        air = lp * 0.55
        out.append((hum + air) * lfo)
    return out


def gen_game_over(sr: int = 24000) -> List[float]:
    notes = [(329.63, 0.20), (261.63, 0.20), (220.0, 0.22), (146.83, 0.46)]
    out: List[float] = []
    for freq, dur in notes:
        n = int(sr * dur)
        for i in range(n):
            t = i / sr
            attack = min(1.0, t / 0.015)
            release = math.exp(-t * 3.8) if dur > 0.3 else min(1.0, (dur - t) / 0.03)
            env = attack * max(0.0, release)
            cyc = (t * freq) % 1.0
            tri = 2.0 * abs(2.0 * cyc - 1.0) - 1.0
            sub = math.sin(2.0 * math.pi * freq * 0.5 * t)
            out.append((0.62 * tri + 0.38 * sub) * env)
    return out


def main() -> None:
    write_models()
    _render_model_png("interceptor", IMG_DIR / "drone.png", yaw_deg=28.0, pitch_deg=-22.0, scale=760.0)
    _render_model_png("tank", IMG_DIR / "tank.png", yaw_deg=-26.0, pitch_deg=-22.0, scale=660.0)
    _write_wav(AUDIO_DIR / "fire.wav", gen_m416_fire(), norm=0.94)
    _write_wav(AUDIO_DIR / "hit.wav", gen_hit_wav(), norm=0.90)
    _write_wav(AUDIO_DIR / "enemy_attack.wav", gen_enemy_attack(), norm=0.92)
    _write_wav(AUDIO_DIR / "enemy_move.wav", gen_enemy_move(), norm=0.45)
    _write_wav(AUDIO_DIR / "game_over.wav", gen_game_over(), norm=0.88)


if __name__ == "__main__":
    main()
