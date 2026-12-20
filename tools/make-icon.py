#!/usr/bin/env python3
"""Estate-language icon: charcoal squircle, brass diamond, paper core,
with a Monterey ridge line. In-house, generated, no borrowed template.
Writes monterey-migration.png (512) and MontereyMigration.icns."""
import struct
from pathlib import Path
from PIL import Image, ImageDraw

BASE = Path(__file__).resolve().parent.parent
CHARCOAL = (38, 38, 42, 255)
BRASS = (176, 141, 87, 255)
PAPER = (242, 237, 228, 255)
MUTED = (120, 118, 112, 255)


def render(size):
    s = size
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    m = int(s * 0.04)
    d.rounded_rectangle([m, m, s - m, s - m], radius=int(s * 0.22), fill=CHARCOAL)
    cx, cy = s // 2, int(s * 0.44)
    r = int(s * 0.26)
    d.polygon([(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)], fill=BRASS)
    r2 = int(s * 0.13)
    d.polygon([(cx, cy - r2), (cx + r2, cy), (cx, cy + r2), (cx - r2, cy)], fill=PAPER)
    # Ridge line under the diamond: three peaks, paper stroke.
    y = int(s * 0.82)
    pts = [(int(s * 0.22), y), (int(s * 0.38), int(s * 0.70)),
           (int(s * 0.50), y), (int(s * 0.62), int(s * 0.70)),
           (int(s * 0.78), y)]
    d.line(pts, fill=PAPER, width=max(2, int(s * 0.018)), joint="curve")
    d.line([(int(s * 0.22), int(s * 0.88)), (int(s * 0.78), int(s * 0.88))],
           fill=MUTED, width=max(2, int(s * 0.012)))
    return img


def icns(png_by_type):
    body = b""
    for typ, data in png_by_type:
        body += typ + struct.pack(">I", len(data) + 8) + data
    return b"icns" + struct.pack(">I", len(body) + 8) + body


def png_bytes(img):
    import io
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


if __name__ == "__main__":
    icon512 = render(512)
    out_png = BASE / "monterey-migration.png"
    icon512.save(out_png)
    entries = [(b"ic09", png_bytes(render(512))), (b"ic08", png_bytes(render(256))),
               (b"ic07", png_bytes(render(128)))]
    out_icns = (BASE / "monterey-migration" / "MontereyMigration.app" /
                "Contents" / "Resources" / "MontereyMigration.icns")
    out_icns.write_bytes(icns(entries))
    print(f"{out_png} {out_png.stat().st_size} bytes")
    print(f"{out_icns} {out_icns.stat().st_size} bytes")
