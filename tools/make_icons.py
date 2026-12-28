#!/usr/bin/env python3
"""Generate SS Call launcher icons (original artwork, stdlib only).

Draws a blue->teal->green rounded square with a white video-camera
glyph. Supersampled 4x for smooth edges. Usage:
  python3 tools/make_icons.py <res-dir>
Writes mipmap-*/ic_launcher.png under <res-dir>.
"""
import os
import struct
import sys
import zlib

SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}
SS = 4  # supersample factor


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def inside_rounded(x, y, w, h, r):
    if x < 0 or y < 0 or x >= w or y >= h:
        return False
    cx = min(max(x, r), w - r)
    cy = min(max(y, r), h - r)
    return (x - cx) ** 2 + (y - cy) ** 2 <= r * r


def pixel(u, v):
    """u,v in 0..1. Returns RGBA."""
    if not inside_rounded(u, v, 1.0, 1.0, 0.22):
        return (0, 0, 0, 0)
    # diagonal gradient blue -> teal -> green
    t = (u + v) / 2
    if t < 0.5:
        bg = lerp((25, 113, 194), (11, 114, 133), t * 2)
    else:
        bg = lerp((11, 114, 133), (12, 166, 120), (t - 0.5) * 2)
    # white video camera: rounded body + triangular lens side
    body = inside_rounded(u - 0.20, v - 0.34, 0.42, 0.32, 0.07)
    # triangle points (0.62,0.44) (0.82,0.32) (0.82,0.68) (0.62,0.56)
    tri = False
    if 0.62 <= u <= 0.82:
        k = (u - 0.62) / 0.20
        top = 0.44 - 0.12 * k
        bottom = 0.56 + 0.12 * k
        tri = top <= v <= bottom
    if body or tri:
        # teal lens dot inside the body
        if (u - 0.41) ** 2 + (v - 0.50) ** 2 <= 0.075 ** 2:
            return (11, 114, 133, 255)
        return (255, 255, 255, 255)
    return bg + (255,)


def render(size):
    rows = []
    big = size * SS
    for y in range(size):
        row = bytearray()
        for x in range(size):
            acc = [0, 0, 0, 0]
            for dy in range(SS):
                for dx in range(SS):
                    p = pixel((x * SS + dx + 0.5) / big,
                              (y * SS + dy + 0.5) / big)
                    for i in range(4):
                        acc[i] += p[i]
            n = SS * SS
            row.extend(bytes(a // n for a in acc))
        rows.append(b"\x00" + bytes(row))
    raw = b"".join(rows)

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9))
    png += chunk(b"IEND", b"")
    return png


def main():
    res = sys.argv[1] if len(sys.argv) > 1 else "android/app/src/main/res"
    for folder, size in SIZES.items():
        path = os.path.join(res, folder)
        os.makedirs(path, exist_ok=True)
        out = os.path.join(path, "ic_launcher.png")
        with open(out, "wb") as f:
            f.write(render(size))
        print("wrote", out, size)


if __name__ == "__main__":
    main()
