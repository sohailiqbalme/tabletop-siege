#!/usr/bin/env python3
"""Generate self-contained PNG sprites, launcher icons, and WAV SFX for Tabletop Siege.

Uses only the Python standard library (zero external dependencies) with 2x
supersampled rasterization for crisp anti-aliased RGBA sprites.
"""

from __future__ import annotations

import math
import os
import random
import struct
import wave
import zlib
from pathlib import Path
from typing import Callable, List, Sequence, Tuple

Color = Tuple[int, int, int, int]
Point = Tuple[float, float]

ROOT = Path(__file__).resolve().parent.parent
IMG_DIR = ROOT / "assets" / "images"
AUDIO_DIR = ROOT / "assets" / "audio"
RES_DIR = ROOT / "android" / "app" / "src" / "main" / "res"


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else (hi if v > hi else v)


def write_png(path: Path, width: int, height: int, rgba: bytes) -> None:
    """Write an 8-bit RGBA PNG file using only stdlib struct + zlib."""
    assert len(rgba) == width * height * 4
    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)  # Filter type 0 (None)
        raw.extend(rgba[y * stride : (y + 1) * stride])

    def chunk(ctype: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


class Canvas:
    """Simple RGBA software rasterizer with alpha compositing."""

    def __init__(self, width: int, height: int) -> None:
        self.w = width
        self.h = height
        self.buf = bytearray(width * height * 4)

    def blend(self, x: int, y: int, color: Color) -> None:
        if x < 0 or y < 0 or x >= self.w or y >= self.h:
            return
        sa = color[3]
        if sa <= 0:
            return
        idx = (y * self.w + x) * 4
        if sa == 255:
            self.buf[idx] = color[0]
            self.buf[idx + 1] = color[1]
            self.buf[idx + 2] = color[2]
            self.buf[idx + 3] = 255
            return

        sr, sg, sb = color[0] / 255.0, color[1] / 255.0, color[2] / 255.0
        saf = sa / 255.0
        dr, dg, db = self.buf[idx] / 255.0, self.buf[idx + 1] / 255.0, self.buf[idx + 2] / 255.0
        daf = self.buf[idx + 3] / 255.0
        out_a = saf + daf * (1.0 - saf)
        if out_a <= 1e-6:
            return
        out_r = (sr * saf + dr * daf * (1.0 - saf)) / out_a
        out_g = (sg * saf + dg * daf * (1.0 - saf)) / out_a
        out_b = (sb * saf + db * daf * (1.0 - saf)) / out_a
        self.buf[idx] = int(clamp(out_r * 255.0 + 0.5, 0, 255))
        self.buf[idx + 1] = int(clamp(out_g * 255.0 + 0.5, 0, 255))
        self.buf[idx + 2] = int(clamp(out_b * 255.0 + 0.5, 0, 255))
        self.buf[idx + 3] = int(clamp(out_a * 255.0 + 0.5, 0, 255))

    def fill_circle(self, cx: float, cy: float, r: float, color: Color) -> None:
        x0 = max(0, int(math.floor(cx - r - 1)))
        x1 = min(self.w - 1, int(math.ceil(cx + r + 1)))
        y0 = max(0, int(math.floor(cy - r - 1)))
        y1 = min(self.h - 1, int(math.ceil(cy + r + 1)))
        r2 = r * r
        for y in range(y0, y1 + 1):
            dy = y + 0.5 - cy
            dy2 = dy * dy
            for x in range(x0, x1 + 1):
                dx = x + 0.5 - cx
                if dx * dx + dy2 <= r2:
                    self.blend(x, y, color)

    def stroke_circle(self, cx: float, cy: float, r: float, thickness: float, color: Color) -> None:
        inner = max(0.0, r - thickness * 0.5)
        outer = r + thickness * 0.5
        in2, out2 = inner * inner, outer * outer
        x0 = max(0, int(math.floor(cx - outer - 1)))
        x1 = min(self.w - 1, int(math.ceil(cx + outer + 1)))
        y0 = max(0, int(math.floor(cy - outer - 1)))
        y1 = min(self.h - 1, int(math.ceil(cy + outer + 1)))
        for y in range(y0, y1 + 1):
            dy = y + 0.5 - cy
            dy2 = dy * dy
            for x in range(x0, x1 + 1):
                dx = x + 0.5 - cx
                d2 = dx * dx + dy2
                if in2 <= d2 <= out2:
                    self.blend(x, y, color)

    def fill_ellipse(self, cx: float, cy: float, rx: float, ry: float, color: Color) -> None:
        x0 = max(0, int(math.floor(cx - rx - 1)))
        x1 = min(self.w - 1, int(math.ceil(cx + rx + 1)))
        y0 = max(0, int(math.floor(cy - ry - 1)))
        y1 = min(self.h - 1, int(math.ceil(cy + ry + 1)))
        for y in range(y0, y1 + 1):
            ny = (y + 0.5 - cy) / ry
            ny2 = ny * ny
            for x in range(x0, x1 + 1):
                nx = (x + 0.5 - cx) / rx
                if nx * nx + ny2 <= 1.0:
                    self.blend(x, y, color)

    def stroke_ellipse(
        self, cx: float, cy: float, rx: float, ry: float, thickness: float, color: Color
    ) -> None:
        # Distance approximation in normalized radial scale
        rx_out, ry_out = rx + thickness * 0.5, ry + thickness * 0.5
        rx_in, ry_in = max(1.0, rx - thickness * 0.5), max(1.0, ry - thickness * 0.5)
        x0 = max(0, int(math.floor(cx - rx_out - 1)))
        x1 = min(self.w - 1, int(math.ceil(cx + rx_out + 1)))
        y0 = max(0, int(math.floor(cy - ry_out - 1)))
        y1 = min(self.h - 1, int(math.ceil(cy + ry_out + 1)))
        for y in range(y0, y1 + 1):
            dy = y + 0.5 - cy
            for x in range(x0, x1 + 1):
                dx = x + 0.5 - cx
                dout = (dx / rx_out) ** 2 + (dy / ry_out) ** 2
                din = (dx / rx_in) ** 2 + (dy / ry_in) ** 2
                if dout <= 1.0 and din >= 1.0:
                    self.blend(x, y, color)

    def fill_round_rect(
        self, x: float, y: float, w: float, h: float, r: float, color: Color
    ) -> None:
        r = min(r, w * 0.5, h * 0.5)
        x0 = max(0, int(math.floor(x)))
        x1 = min(self.w - 1, int(math.ceil(x + w)))
        y0 = max(0, int(math.floor(y)))
        y1 = min(self.h - 1, int(math.ceil(y + h)))
        cx_min, cx_max = x + r, x + w - r
        cy_min, cy_max = y + r, y + h - r
        r2 = r * r
        for py in range(y0, y1 + 1):
            fy = py + 0.5
            for px in range(x0, x1 + 1):
                fx = px + 0.5
                if cx_min <= fx <= cx_max or cy_min <= fy <= cy_max:
                    if x <= fx <= x + w and y <= fy <= y + h:
                        self.blend(px, py, color)
                else:
                    cx = cx_min if fx < cx_min else cx_max
                    cy = cy_min if fy < cy_min else cy_max
                    if (fx - cx) ** 2 + (fy - cy) ** 2 <= r2:
                        self.blend(px, py, color)

    def draw_capsule(
        self, x1: float, y1: float, x2: float, y2: float, thickness: float, color: Color
    ) -> None:
        r = thickness * 0.5
        r2 = r * r
        vx, vy = x2 - x1, y2 - y1
        seg_len2 = vx * vx + vy * vy
        x0 = max(0, int(math.floor(min(x1, x2) - r - 1)))
        xmax = min(self.w - 1, int(math.ceil(max(x1, x2) + r + 1)))
        y0 = max(0, int(math.floor(min(y1, y2) - r - 1)))
        ymax = min(self.h - 1, int(math.ceil(max(y1, y2) + r + 1)))
        for py in range(y0, ymax + 1):
            fy = py + 0.5
            for px in range(x0, xmax + 1):
                fx = px + 0.5
                if seg_len2 <= 1e-6:
                    dx, dy = fx - x1, fy - y1
                else:
                    t = clamp(((fx - x1) * vx + (fy - y1) * vy) / seg_len2, 0.0, 1.0)
                    dx = fx - (x1 + t * vx)
                    dy = fy - (y1 + t * vy)
                if dx * dx + dy * dy <= r2:
                    self.blend(px, py, color)

    def fill_polygon(self, points: Sequence[Point], color: Color) -> None:
        n = len(points)
        if n < 3:
            return
        min_x = max(0, int(math.floor(min(p[0] for p in points))))
        max_x = min(self.w - 1, int(math.ceil(max(p[0] for p in points))))
        min_y = max(0, int(math.floor(min(p[1] for p in points))))
        max_y = min(self.h - 1, int(math.ceil(max(p[1] for p in points))))
        for py in range(min_y, max_y + 1):
            fy = py + 0.5
            xs: List[float] = []
            for i in range(n):
                x1, y1 = points[i]
                x2, y2 = points[(i + 1) % n]
                if (y1 <= fy < y2) or (y2 <= fy < y1):
                    t = (fy - y1) / (y2 - y1)
                    xs.append(x1 + t * (x2 - x1))
            xs.sort()
            for i in range(0, len(xs) - 1, 2):
                lx = max(min_x, int(math.ceil(xs[i] - 0.5)))
                rx = min(max_x, int(math.floor(xs[i + 1] - 0.5)))
                for px in range(lx, rx + 1):
                    self.blend(px, py, color)

    def downscale_to(self, target_w: int, target_h: int) -> bytes:
        """Area-average downscale using premultiplied alpha for crisp edges."""
        out = bytearray(target_w * target_h * 4)
        sx = self.w / target_w
        sy = self.h / target_h
        for ty in range(target_h):
            y0 = int(ty * sy)
            y1 = min(self.h, int((ty + 1) * sy))
            if y1 <= y0:
                y1 = y0 + 1
            for tx in range(target_w):
                x0 = int(tx * sx)
                x1 = min(self.w, int((tx + 1) * sx))
                if x1 <= x0:
                    x1 = x0 + 1
                sum_a = 0.0
                sum_r = 0.0
                sum_g = 0.0
                sum_b = 0.0
                count = (y1 - y0) * (x1 - x0)
                for y in range(y0, y1):
                    row = y * self.w * 4
                    for x in range(x0, x1):
                        i = row + x * 4
                        a = self.buf[i + 3] / 255.0
                        sum_a += a
                        sum_r += (self.buf[i] / 255.0) * a
                        sum_g += (self.buf[i + 1] / 255.0) * a
                        sum_b += (self.buf[i + 2] / 255.0) * a
                avg_a = sum_a / count
                oidx = (ty * target_w + tx) * 4
                if avg_a <= 1e-6:
                    continue
                out[oidx] = int(clamp((sum_r / sum_a) * 255.0 + 0.5, 0, 255))
                out[oidx + 1] = int(clamp((sum_g / sum_a) * 255.0 + 0.5, 0, 255))
                out[oidx + 2] = int(clamp((sum_b / sum_a) * 255.0 + 0.5, 0, 255))
                out[oidx + 3] = int(clamp(avg_a * 255.0 + 0.5, 0, 255))
        return bytes(out)


def render_drone(size: int = 512) -> bytes:
    """High-contrast toy-style quad-rotor drone sprite (front 3/4 view)."""
    c = Canvas(size, size)
    outline: Color = (18, 22, 28, 255)
    metal_dark: Color = (55, 65, 81, 255)
    metal_mid: Color = (100, 116, 139, 255)
    metal_light: Color = (176, 190, 208, 255)
    body_orange: Color = (255, 102, 26, 255)
    body_orange_hi: Color = (255, 152, 64, 255)
    body_orange_dk: Color = (196, 62, 12, 255)
    rotor_blur: Color = (110, 231, 255, 120)
    rotor_ring: Color = (56, 189, 248, 220)
    eye_glow: Color = (34, 211, 238, 255)
    eye_core: Color = (224, 247, 255, 255)
    warn_red: Color = (239, 68, 68, 255)

    cx, cy = 256.0, 264.0

    # Landing skids (bottom)
    for sign in (-1, 1):
        c.draw_capsule(cx + sign * 48, cy + 44, cx + sign * 64, cy + 108, 22, outline)
        c.draw_capsule(cx + sign * 48, cy + 44, cx + sign * 64, cy + 108, 12, metal_mid)
        c.draw_capsule(cx + sign * 42, cy + 110, cx + sign * 86, cy + 110, 24, outline)
        c.draw_capsule(cx + sign * 42, cy + 110, cx + sign * 86, cy + 110, 14, metal_dark)

    # Rotor arms
    rotors = [
        (106.0, 152.0, 74.0, 26.0),
        (406.0, 152.0, 74.0, 26.0),
        (92.0, 294.0, 62.0, 22.0),
        (420.0, 294.0, 62.0, 22.0),
    ]
    for rx, ry, _, _ in rotors:
        c.draw_capsule(cx, cy - 10, rx, ry + 18, 34, outline)
        c.draw_capsule(cx, cy - 10, rx, ry + 18, 20, metal_dark)
        c.draw_capsule(cx, cy - 14, rx, ry + 14, 7, metal_light)

    # Rotor blur discs and motor pods
    for rx, ry, rw, rh in rotors:
        # Motor pod
        c.fill_round_rect(rx - 22, ry - 4, 44, 42, 14, outline)
        c.fill_round_rect(rx - 15, ry + 3, 30, 28, 10, metal_mid)
        c.fill_round_rect(rx - 10, ry + 6, 12, 18, 5, metal_light)
        # Spinning rotor disc
        c.fill_ellipse(rx, ry - 10, rw + 5, rh + 5, outline)
        c.fill_ellipse(rx, ry - 10, rw, rh, rotor_blur)
        c.stroke_ellipse(rx, ry - 10, rw - 2, rh - 2, 7, rotor_ring)
        # Rotor blades
        c.draw_capsule(rx - rw * 0.85, ry - 10, rx + rw * 0.85, ry - 10, 9, (226, 232, 240, 210))
        # Hub cap
        c.fill_circle(rx, ry - 10, 13, outline)
        c.fill_circle(rx, ry - 10, 8, body_orange)

    # Main armored chassis hull
    c.fill_round_rect(cx - 98, cy - 66, 196, 118, 52, outline)
    c.fill_round_rect(cx - 88, cy - 56, 176, 98, 46, body_orange_dk)
    c.fill_round_rect(cx - 84, cy - 54, 168, 76, 40, body_orange)
    # Top highlight dome
    c.fill_ellipse(cx, cy - 34, 60, 18, body_orange_hi)

    # Side armor cheek vents
    for sign in (-1, 1):
        c.fill_round_rect(cx + sign * 58 - 16, cy - 12, 32, 30, 8, outline)
        c.fill_round_rect(cx + sign * 58 - 11, cy - 7, 22, 20, 5, metal_dark)
        c.fill_circle(cx + sign * 58, cy + 3, 5, warn_red)

    # Front visor housing
    c.fill_round_rect(cx - 52, cy - 28, 104, 62, 28, outline)
    c.fill_round_rect(cx - 44, cy - 20, 88, 46, 22, metal_dark)
    # Glowing optic eye
    c.fill_circle(cx, cy + 3, 22, outline)
    c.fill_circle(cx, cy + 3, 17, eye_glow)
    c.fill_circle(cx, cy + 3, 9, eye_core)
    c.fill_circle(cx - 6, cy - 4, 5, (255, 255, 255, 240))

    # Antenna fin on top
    c.draw_capsule(cx, cy - 60, cx, cy - 104, 18, outline)
    c.draw_capsule(cx, cy - 60, cx, cy - 104, 9, metal_mid)
    c.fill_circle(cx, cy - 108, 13, outline)
    c.fill_circle(cx, cy - 108, 8, warn_red)

    return c.downscale_to(256, 256)


def render_tank(size: int = 512) -> bytes:
    """High-contrast toy-style armored battle tank sprite (front assault view)."""
    c = Canvas(size, size)
    outline: Color = (18, 22, 28, 255)
    tread_dark: Color = (38, 44, 52, 255)
    tread_rib: Color = (71, 85, 105, 255)
    wheel_silver: Color = (186, 198, 212, 255)
    hull_dark: Color = (54, 94, 42, 255)
    hull_main: Color = (92, 148, 62, 255)
    hull_hi: Color = (146, 204, 96, 255)
    steel_dark: Color = (55, 65, 81, 255)
    steel_light: Color = (148, 163, 184, 255)
    stripe_yellow: Color = (250, 204, 21, 255)
    badge_red: Color = (220, 38, 38, 255)
    muzzle_amber: Color = (251, 146, 60, 255)

    # Treads (left and right)
    for tx in (58, 360):
        c.fill_round_rect(tx, 232, 94, 198, 28, outline)
        c.fill_round_rect(tx + 10, 242, 74, 178, 22, tread_dark)
        for ry in range(258, 412, 24):
            c.fill_round_rect(tx + 14, ry, 66, 11, 4, tread_rib)
        # Inner road-wheel rim hint
        for wy in (276, 330, 384):
            c.fill_circle(tx + 47, wy, 14, outline)
            c.fill_circle(tx + 47, wy, 8, wheel_silver)

    # Lower armored hull / skirt
    c.fill_round_rect(112, 240, 288, 162, 32, outline)
    c.fill_round_rect(124, 252, 264, 138, 24, hull_dark)
    c.fill_round_rect(128, 256, 256, 98, 20, hull_main)
    # Bevel highlight strip
    c.fill_round_rect(144, 266, 224, 18, 8, hull_hi)

    # Hazard stripe plate on lower front glacis
    c.fill_round_rect(148, 344, 216, 34, 8, outline)
    c.fill_round_rect(154, 350, 204, 22, 5, tread_dark)
    for sx in range(158, 346, 32):
        c.fill_polygon(
            [(sx, 372), (sx + 16, 372), (sx + 26, 350), (sx + 10, 350)],
            stripe_yellow,
        )

    # Headlights
    for hx in (162, 350):
        c.fill_circle(hx, 304, 22, outline)
        c.fill_circle(hx, 304, 15, (254, 249, 195, 255))
        c.fill_circle(hx - 4, 300, 6, (255, 255, 255, 255))

    # Antenna behind turret
    c.draw_capsule(332, 178, 356, 74, 16, outline)
    c.draw_capsule(332, 178, 356, 74, 8, steel_light)
    c.fill_circle(358, 70, 12, outline)
    c.fill_circle(358, 70, 7, badge_red)

    # Turret body
    c.fill_round_rect(134, 128, 244, 134, 46, outline)
    c.fill_round_rect(146, 140, 220, 110, 38, hull_dark)
    c.fill_round_rect(150, 142, 212, 82, 34, hull_main)
    c.fill_ellipse(256, 160, 74, 14, hull_hi)

    # Commander hatch on top
    c.fill_round_rect(198, 96, 116, 46, 18, outline)
    c.fill_round_rect(208, 106, 96, 28, 12, steel_dark)
    c.fill_round_rect(220, 110, 56, 10, 5, steel_light)

    # Side warning badges on turret
    for bx in (180, 332):
        c.fill_circle(bx, 196, 20, outline)
        c.fill_circle(bx, 196, 14, badge_red)
        c.fill_circle(bx, 196, 6, stripe_yellow)

    # Forward cannon barrel (foreshortened toy cannon aiming at viewer)
    c.fill_circle(256, 216, 56, outline)
    c.fill_circle(256, 216, 45, steel_dark)
    c.fill_circle(256, 216, 36, steel_light)
    c.fill_circle(256, 222, 30, outline)
    c.fill_circle(256, 222, 22, (24, 28, 36, 255))
    c.stroke_circle(256, 222, 27, 7, muzzle_amber)
    c.fill_circle(256, 222, 10, (120, 53, 15, 255))

    return c.downscale_to(256, 256)


def render_crosshair(size: int = 512) -> bytes:
    """High-visibility tactical AR crosshair with dark backing halo."""
    c = Canvas(size, size)
    cx = cy = 256.0
    halo: Color = (0, 0, 0, 175)
    neon: Color = (52, 255, 160, 255)
    white: Color = (240, 255, 248, 255)

    # Draw dark halo pass first so foreground strokes merge seamlessly
    c.stroke_circle(cx, cy, 164, 26, halo)
    c.stroke_circle(cx, cy, 88, 16, halo)
    ticks = [
        (cx, cy - 216, cx, cy - 114),
        (cx, cy + 114, cx, cy + 216),
        (cx - 216, cy, cx - 114, cy),
        (cx + 114, cy, cx + 216, cy),
    ]
    inner_ticks = [
        (cx, cy - 64, cx, cy - 26),
        (cx, cy + 26, cx, cy + 64),
        (cx - 64, cy, cx - 26, cy),
        (cx + 26, cy, cx + 64, cy),
    ]
    for x1, y1, x2, y2 in ticks:
        c.draw_capsule(x1, y1, x2, y2, 30, halo)
    for x1, y1, x2, y2 in inner_ticks:
        c.draw_capsule(x1, y1, x2, y2, 16, halo)
    c.fill_circle(cx, cy, 19, halo)

    # Foreground pass
    c.stroke_circle(cx, cy, 164, 12, neon)
    c.stroke_circle(cx, cy, 88, 7, white)
    for x1, y1, x2, y2 in ticks:
        c.draw_capsule(x1, y1, x2, y2, 14, neon)
    for x1, y1, x2, y2 in inner_ticks:
        c.draw_capsule(x1, y1, x2, y2, 7, white)

    # Center dot
    c.fill_circle(cx, cy, 11, (255, 82, 82, 255))
    c.fill_circle(cx, cy, 5, (255, 255, 255, 255))

    return c.downscale_to(256, 256)


def star_points(
    cx: float, cy: float, spikes: int, outer_r: float, inner_r: float, angle_offset: float = 0.0
) -> List[Point]:
    pts: List[Point] = []
    step = math.pi / spikes
    for i in range(spikes * 2):
        r = outer_r if i % 2 == 0 else inner_r
        ang = angle_offset + i * step
        pts.append((cx + math.cos(ang) * r, cy + math.sin(ang) * r))
    return pts


def render_explosion(size: int = 512) -> bytes:
    """Bold comic/toy starburst explosion sprite with crisp outline."""
    c = Canvas(size, size)
    cx = cy = 256.0
    outline: Color = (35, 14, 14, 255)
    crimson: Color = (220, 38, 38, 255)
    orange: Color = (255, 115, 22, 255)
    yellow: Color = (255, 222, 48, 255)
    core: Color = (255, 255, 240, 255)

    # Outer burst silhouette
    c.fill_polygon(star_points(cx, cy, 12, 226, 124, 0.12), outline)
    c.fill_polygon(star_points(cx, cy, 12, 210, 114, 0.12), crimson)
    # Mid orange burst
    c.fill_polygon(star_points(cx, cy, 10, 182, 92, 0.36), orange)
    # Inner yellow flash
    c.fill_polygon(star_points(cx, cy, 8, 134, 62, 0.0), yellow)
    # White-hot center
    c.fill_circle(cx, cy, 58, core)

    # Flying sparks around edges
    sparks = [
        (74, 86, 16),
        (438, 92, 15),
        (456, 408, 16),
        (76, 404, 15),
        (256, 36, 12),
    ]
    for sx, sy, sr in sparks:
        c.fill_circle(sx, sy, sr + 6, outline)
        c.fill_circle(sx, sy, sr, orange)
        c.fill_circle(sx - 2, sy - 2, sr * 0.5, yellow)

    return c.downscale_to(256, 256)


def render_launcher_icon(size: int) -> bytes:
    """Crisp tactical app icon scaled cleanly to Android mipmap sizes."""
    base = 512
    c = Canvas(base, base)
    # Rounded tactical slate badge
    c.fill_round_rect(24, 24, 464, 464, 104, (15, 23, 42, 255))
    c.fill_round_rect(44, 44, 424, 424, 88, (30, 41, 59, 255))
    # Subtle radar rings
    c.stroke_circle(256, 256, 178, 10, (52, 255, 160, 75))
    c.stroke_circle(256, 256, 118, 10, (52, 255, 160, 120))
    # Reticle cross
    c.draw_capsule(256, 62, 256, 142, 24, (52, 255, 160, 255))
    c.draw_capsule(256, 370, 256, 450, 24, (52, 255, 160, 255))
    c.draw_capsule(62, 256, 142, 256, 24, (52, 255, 160, 255))
    c.draw_capsule(370, 256, 450, 256, 24, (52, 255, 160, 255))
    # Stylized orange drone center diamond
    c.fill_polygon([(256, 178), (344, 256), (256, 334), (168, 256)], (18, 22, 28, 255))
    c.fill_polygon([(256, 194), (326, 256), (256, 318), (186, 256)], (255, 102, 26, 255))
    c.fill_circle(256, 256, 28, (34, 211, 238, 255))
    c.fill_circle(248, 248, 10, (255, 255, 255, 255))
    return c.downscale_to(size, size)


def write_wav(path: Path, samples: Sequence[float], sample_rate: int = 22050) -> None:
    """Write a mono 16-bit PCM WAV file normalized safely below clipping."""
    peak = max((abs(s) for s in samples), default=1.0)
    scale = 0.88 / max(peak, 1e-6)
    pcm = struct.pack(
        f"<{len(samples)}h",
        *[int(clamp(s * scale * 32767.0, -32767, 32767)) for s in samples],
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(sample_rate)
        wf.writeframes(pcm)


def gen_fire_wav(sr: int = 22050) -> List[float]:
    dur = 0.14
    n = int(sr * dur)
    rng = random.Random(42)
    phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / sr
        env = min(1.0, t / 0.004) * math.exp(-t * 24.0)
        freq = 140.0 + 780.0 * math.exp(-t * 28.0)
        phase += 2.0 * math.pi * freq / sr
        tone = math.sin(phase) + 0.35 * math.sin(2.0 * phase)
        punch = (rng.uniform(-1.0, 1.0)) * math.exp(-t * 95.0) * 0.55
        out.append((tone * 0.8 + punch) * env)
    return out


def gen_hit_wav(sr: int = 22050) -> List[float]:
    dur = 0.20
    n = int(sr * dur)
    rng = random.Random(7)
    phase = 0.0
    out: List[float] = []
    for i in range(n):
        t = i / sr
        env = min(1.0, t / 0.003) * math.exp(-t * 18.0)
        freq = 75.0 + 220.0 * math.exp(-t * 32.0)
        phase += 2.0 * math.pi * freq / sr
        thud = math.sin(phase) * 0.85
        crunch = rng.uniform(-1.0, 1.0) * math.exp(-t * 30.0) * 0.5
        ping = math.sin(2.0 * math.pi * 680.0 * t) * math.exp(-t * 42.0) * 0.25
        out.append((thud + crunch + ping) * env)
    return out


def gen_game_over_wav(sr: int = 22050) -> List[float]:
    notes = [(440.0, 0.16), (349.23, 0.16), (293.66, 0.18), (220.0, 0.36)]
    out: List[float] = []
    for freq, dur in notes:
        n = int(sr * dur)
        for i in range(n):
            t = i / sr
            attack = min(1.0, t / 0.012)
            release = math.exp(-t * 4.2) if dur > 0.2 else min(1.0, (dur - t) / 0.03)
            env = attack * max(0.0, release)
            # Warm retro triangle + subtle 2nd harmonic
            cyc = (t * freq) % 1.0
            tri = 2.0 * abs(2.0 * cyc - 1.0) - 1.0
            sine = math.sin(2.0 * math.pi * freq * t)
            out.append((0.65 * tri + 0.35 * sine) * env)
    return out


def main() -> None:
    sprites = {
        "drone.png": render_drone,
        "tank.png": render_tank,
        "crosshair.png": render_crosshair,
        "explosion.png": render_explosion,
    }
    for name, fn in sprites.items():
        path = IMG_DIR / name
        write_png(path, 256, 256, fn())
        print(f"wrote {path} ({path.stat().st_size} bytes)")

    sfx = {
        "fire.wav": gen_fire_wav,
        "hit.wav": gen_hit_wav,
        "game_over.wav": gen_game_over_wav,
    }
    for name, fn in sfx.items():
        path = AUDIO_DIR / name
        write_wav(path, fn())
        print(f"wrote {path} ({path.stat().st_size} bytes)")

    mipmaps = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, sz in mipmaps.items():
        path = RES_DIR / folder / "ic_launcher.png"
        write_png(path, sz, sz, render_launcher_icon(sz))
        print(f"wrote {path} ({path.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
