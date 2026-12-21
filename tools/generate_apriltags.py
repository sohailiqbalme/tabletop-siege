#!/usr/bin/env python3
"""Generate 100% genuine printable AprilTag tag36h11 PNGs directly from
the vendored official C source (android/app/src/main/cpp/apriltag/tag36h11.c).
"""

from __future__ import annotations

import re
import struct
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
C_SRC = ROOT / "android" / "app" / "src" / "main" / "cpp" / "apriltag" / "tag36h11.c"
OUT_DIR = ROOT / "assets" / "markers"

TARGET_IDS = [0, 1, 2, 3, 10, 20, 21]


def write_png_rgb(path: Path, size: int, grid: list[list[int]], scale: int = 32) -> None:
    w = h = size * scale
    raw = bytearray()
    for gy in range(size):
        row = bytearray([0])
        for gx in range(size):
            v = grid[gy][gx]
            row.extend(bytes([v, v, v]) * scale)
        for _ in range(scale):
            raw.extend(row)

    def chunk(ctype: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def main() -> None:
    src = C_SRC.read_text()
    codes_match = re.search(r"static\s+uint64_t\s+codedata\[\d+\]\s*=\s*\{([^}]+)\}", src)
    if not codes_match:
        raise SystemExit("Could not find codedata in tag36h11.c")
    codes = [int(x, 16) for x in re.findall(r"0x[0-9a-fA-F]+", codes_match.group(1))]

    nbits = int(re.search(r"tf->nbits\s*=\s*(\d+)", src).group(1))
    width_at_border = int(re.search(r"tf->width_at_border\s*=\s*(\d+)", src).group(1))
    total_width = int(re.search(r"tf->total_width\s*=\s*(\d+)", src).group(1))
    bx = [int(v) for _, v in sorted((int(i), int(v)) for i, v in re.findall(r"tf->bit_x\[(\d+)\]\s*=\s*(\d+);", src))]
    by = [int(v) for _, v in sorted((int(i), int(v)) for i, v in re.findall(r"tf->bit_y\[(\d+)\]\s*=\s*(\d+);", src))]
    assert len(bx) == nbits and len(by) == nbits

    # tag36h11 uses total_width=10 with 1px white border inside, data at [2..7], black border at [1..8]
    # Wait: bit_x/bit_y in tag36h11.c are indexed in [1..6] inside the 8x8 border [0..7] -> offset by +1 inside total_width=10!
    pad = 1
    full_sz = total_width + pad * 2
    border_off = (total_width - width_at_border) // 2

    for tid in TARGET_IDS:
        code = codes[tid]
        grid = [[255] * full_sz for _ in range(full_sz)]
        # Black outer ring
        b0 = pad + border_off
        b1 = b0 + width_at_border - 1
        for y in range(b0, b1 + 1):
            for x in range(b0, b1 + 1):
                if x == b0 or x == b1 or y == b0 or y == b1:
                    grid[y][x] = 0
        # Data bits: bit 1 = white (255), bit 0 = black (0)
        for i in range(nbits):
            bit = (code >> (nbits - 1 - i)) & 1
            gx = b0 + bx[i]
            gy = b0 + by[i]
            grid[gy][gx] = 255 if bit else 0

        out = OUT_DIR / f"tag36h11_{tid}.png"
        write_png_rgb(out, full_sz, grid, scale=32)
        print(f"wrote {out} ({full_sz * 32}x{full_sz * 32}, {out.stat().st_size}B)")


if __name__ == "__main__":
    main()
