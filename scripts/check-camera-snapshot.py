#!/usr/bin/env python3
import struct
import sys
import zlib
from pathlib import Path


def read_png(path: Path):
    data = path.read_bytes()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"{path} is not a PNG")
    offset = 8
    width = height = None
    raw = b""
    while offset < len(data):
        length = struct.unpack(">I", data[offset:offset + 4])[0]
        kind = data[offset + 4:offset + 8]
        chunk = data[offset + 8:offset + 8 + length]
        offset += 12 + length
        if kind == b"IHDR":
            width, height, bit_depth, color_type = struct.unpack(">IIBB", chunk[:10])
            if bit_depth != 8 or color_type not in (2, 6):
                raise SystemExit(f"unsupported PNG format {bit_depth}/{color_type}")
        elif kind == b"IDAT":
            raw += chunk
        elif kind == b"IEND":
            break
    rows = zlib.decompress(raw)
    channels = 4 if color_type == 6 else 3
    stride = width * channels
    pixels = []
    previous = bytearray(stride)
    index = 0
    for _ in range(height):
        filter_type = rows[index]
        index += 1
        row = bytearray(rows[index:index + stride])
        index += stride
        for i in range(stride):
            left = row[i - channels] if i >= channels else 0
            up = previous[i]
            up_left = previous[i - channels] if i >= channels else 0
            if filter_type == 1:
                row[i] = (row[i] + left) & 255
            elif filter_type == 2:
                row[i] = (row[i] + up) & 255
            elif filter_type == 3:
                row[i] = (row[i] + ((left + up) // 2)) & 255
            elif filter_type == 4:
                estimate = left + up - up_left
                pa, pb, pc = abs(estimate - left), abs(estimate - up), abs(estimate - up_left)
                nearest = left if pa <= pb and pa <= pc else (up if pb <= pc else up_left)
                row[i] = (row[i] + nearest) & 255
            elif filter_type != 0:
                raise SystemExit(f"unsupported PNG filter {filter_type}")
        pixels.append(row)
        previous = row
    return width, height, channels, pixels


def main():
    path = Path(sys.argv[1])
    if not path.exists():
        raise SystemExit(f"missing snapshot {path}")
    width, height, channels, rows = read_png(path)
    placeholder = 0
    warm = 0
    total = width * height
    for row in rows:
        for x in range(width):
            i = x * channels
            r, g, b = row[i], row[i + 1], row[i + 2]
            if r > 220 and g > 200 and b < 80:
                placeholder += 1
            if r > 180 and g < 80 and b < 80:
                placeholder += 1
            if r > 120 and g > 60 and b < 120:
                warm += 1
    print(f"snapshot {width}x{height} placeholder={placeholder} warm={warm}")
    if placeholder / total > 0.01:
        raise SystemExit("snapshot contains the yellow/red shader failure placeholder")
    if warm / total < 0.12:
        raise SystemExit("snapshot is missing the camera background")


if __name__ == "__main__":
    main()
