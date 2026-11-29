"""Small helpers for tests/run_tests.sh (standard library only).

  python3 tests/helpers.py col <manifest.csv> <file-name> <column>   value of one manifest cell
  python3 tests/helpers.py size <image.png>                          "<width> <height>"
  python3 tests/helpers.py bar <image.png>                           length in px of the drawn scale bar
"""
import csv
import struct
import sys
import zlib


def col(manifest, fname, column):
    with open(manifest, newline="") as f:
        for row in csv.DictReader(f):
            if row["file"] == fname:
                return row[column]
    raise SystemExit(f"{fname} not in {manifest}")


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"{path} is not a PNG")
    return struct.unpack(">II", head[16:24])


def png_rows(path):
    """Decode an 8-bit RGB or RGBA PNG into rows of (r, g, b) tuples."""
    data = open(path, "rb").read()
    pos, idat = 8, b""
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        chunk = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            w, h, depth, ctype = struct.unpack(">IIBB", chunk[:10])
        elif kind == b"IDAT":
            idat += chunk
        pos += 12 + length
    if depth != 8 or ctype not in (2, 6):
        raise SystemExit(f"unsupported PNG (bit depth {depth}, colour type {ctype})")
    bpp = 3 if ctype == 2 else 4
    raw = zlib.decompress(idat)
    stride = w * bpp
    prev = bytearray(stride)
    rows = []
    i = 0
    for _ in range(h):
        ftype = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if ftype == 1:
                line[x] = (line[x] + a) & 255
            elif ftype == 2:
                line[x] = (line[x] + b) & 255
            elif ftype == 3:
                line[x] = (line[x] + ((a + b) >> 1)) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + pr) & 255
        rows.append([tuple(line[x:x + 3]) for x in range(0, stride, bpp)])
        prev = line
    return rows


def bar_length(path):
    """Longest run of pure white pixels bounded by black on both sides (the bar and its outline)."""
    best = 0
    rows = png_rows(path)
    for row in rows[len(rows) // 2:]:
        x, n = 0, len(row)
        while x < n:
            if row[x] == (255, 255, 255) and x > 0 and row[x - 1] == (0, 0, 0):
                end = x
                while end < n and row[end] == (255, 255, 255):
                    end += 1
                if end < n and row[end] == (0, 0, 0):
                    best = max(best, end - x)
                x = end
            else:
                x += 1
    return best


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "col":
        print(col(*sys.argv[2:5]))
    elif cmd == "size":
        print(*png_size(sys.argv[2]))
    elif cmd == "bar":
        print(bar_length(sys.argv[2]))
    else:
        raise SystemExit(__doc__)
