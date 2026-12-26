#!/usr/bin/env python3
"""Takes the picture the app wrote into its log (`-look seconds`) out of it.

Fails if there is none, or if it is one flat colour: a sky with nothing under
it is what a scene that does not draw looks like.
"""
import base64
import struct
import sys
import zlib

log, target = sys.argv[1:]
lines = open(log, encoding="utf-8", errors="replace").read().splitlines()
seen = [line[5:] for line in lines if line.startswith("view ")]
open(log, "w", encoding="utf-8").write("\n".join(line for line in lines if not line.startswith("view ")) + "\n")
if not seen or not seen[-1]:
    sys.exit(f"::error::{log}: the app did not say what its 3D view shows")
png = base64.b64decode(seen[-1])
open(target, "wb").write(png)

at, packed, width, height, depth, kind = 8, b"", 0, 0, 0, 0
while at < len(png):
    size, name = struct.unpack(">I4s", png[at:at + 8])
    body = png[at + 8:at + 8 + size]
    if name == b"IHDR":
        width, height, depth, kind = struct.unpack(">IIBB", body[:10])
    elif name == b"IDAT":
        packed += body
    at += size + 12
# A picture of many colours does not pack: a flat one shrinks to nothing.
per_pixel = len(packed) / max(1, width * height)
print(f"{target}: {width}×{height}, {per_pixel:.2f} bytes a pixel")
if per_pixel < 0.4:
    sys.exit(f"::error::{target}: the 3D view is all but empty")
