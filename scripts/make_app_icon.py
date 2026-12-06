#!/usr/bin/env python3
"""Generate the enssa app icon, its dark/tinted variants, and the launch logo.

Concept: a segmented tachometer arc on carbon black. The segments heat up from
graphite to amber to redline red, and a white needle is pinned into the redline
zone. No letters, no brand marks; it reads as "engine at full revs" at 60 px.

Outputs (paths relative to the repo root):
  EngineSound/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png         (RGB, no alpha)
  EngineSound/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024-dark.png    (RGB, no alpha)
  EngineSound/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024-tinted.png  (RGB, grayscale)
  EngineSound/Resources/Assets.xcassets/LaunchLogo.imageset/LaunchLogo@{1,2,3}x.png (RGBA, transparent)
  design/icon-preview.png  (1024 + home-screen sizes on a wallpaper, for review)

The launch logo geometry is mirrored in Swift by `BrandMark` (DesignSystem/BrandMark.swift):
same arc span, segment count, gap, stroke ratio, and needle-at-rest angle. If you change
a constant here, change it there too.

Usage: python3 scripts/make_app_icon.py
Requires: Pillow, numpy.
"""
from __future__ import annotations

import math
import os
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ASSETS = ROOT / "EngineSound" / "Resources" / "Assets.xcassets"
DESIGN = ROOT / "design"

SS = 4  # supersampling factor for anti-aliasing

# ---- Palette (keep in sync with DesignSystem/Theme.swift) -------------------------------
CARBON = (7, 8, 10)          # #07080A
CARBON_LIFT = (24, 26, 31)   # #181A1F
TRACK = (38, 41, 48)         # #262930
WHITE = (244, 245, 247)      # #F4F5F7
REDLINE = (255, 36, 56)      # #FF2438
HEAT = (255, 106, 26)        # #FF6A1A
EMBER = (255, 178, 63)       # #FFB23F

# ---- Mark geometry (fractions of the canvas; mirrored in BrandMark.swift) ---------------
ARC_START_DEG = 135.0        # screen degrees, 0 = +x, clockwise positive (y down)
ARC_SWEEP_DEG = 270.0
SEGMENTS = 9
GAP_DEG = 4.0
REDLINE_FROM = 7.0 / 9.0     # fraction of the sweep where the redline zone starts


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def heat_color(t: float):
    """0..1 along the arc -> graphite-ish amber .. heat .. redline."""
    if t < 0.34:
        return lerp((92, 97, 108), (176, 180, 188), t / 0.34)   # cool graphite -> steel (low revs)
    if t < REDLINE_FROM:
        return lerp(EMBER, HEAT, (t - 0.34) / (REDLINE_FROM - 0.34))
    return REDLINE


def arc_polygon(cx, cy, r_out, r_in, a0, a1, steps=48):
    pts = []
    for i in range(steps + 1):
        a = math.radians(a0 + (a1 - a0) * i / steps)
        pts.append((cx + r_out * math.cos(a), cy + r_out * math.sin(a)))
    for i in range(steps, -1, -1):
        a = math.radians(a0 + (a1 - a0) * i / steps)
        pts.append((cx + r_in * math.cos(a), cy + r_in * math.sin(a)))
    return pts


def slanted_segment(cx, cy, r_out, r_in, a0, a1, skew_deg):
    """Arc segment whose ends are cut at a slant (outer edge leads), for a sense of speed."""
    pts = []
    steps = 32
    for i in range(steps + 1):
        a = math.radians(a0 + skew_deg + (a1 - a0) * i / steps)
        pts.append((cx + r_out * math.cos(a), cy + r_out * math.sin(a)))
    for i in range(steps, -1, -1):
        a = math.radians(a0 + (a1 - a0) * i / steps)
        pts.append((cx + r_in * math.cos(a), cy + r_in * math.sin(a)))
    return pts


def draw_mark(size: int, *, lit: float, tinted: bool = False, background: bool = True,
              needle_frac: float = 0.86, glow: bool = True, track_only_color=None) -> Image.Image:
    """Render the mark at `size` px. `lit` = fraction of segments lit (0..1)."""
    S = size * SS
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # Mark geometry, relative to canvas
    cx, cy = S * 0.5, S * 0.515
    r_out = S * 0.385
    stroke = S * 0.125
    r_in = r_out - stroke

    per = (ARC_SWEEP_DEG - GAP_DEG * (SEGMENTS - 1)) / SEGMENTS

    def seg_angles(i):
        a0 = ARC_START_DEG + i * (per + GAP_DEG)
        return a0, a0 + per

    def gray(c):
        g = int(0.30 * c[0] + 0.59 * c[1] + 0.11 * c[2])
        return (g, g, g)

    # --- glow layer (behind the lit redline segments) ---
    if glow:
        glow_img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        gd = ImageDraw.Draw(glow_img)
        for i in range(SEGMENTS):
            t = (i + 0.5) / SEGMENTS
            if t > lit or t < REDLINE_FROM - 0.12:
                continue
            a0, a1 = seg_angles(i)
            col = heat_color(t)
            if tinted:
                col = gray(col)
            gd.polygon(arc_polygon(cx, cy, r_out + stroke * 0.25, r_in - stroke * 0.25, a0, a1),
                       fill=col + (200,))
        glow_img = glow_img.filter(ImageFilter.GaussianBlur(S * 0.045))
        img = Image.alpha_composite(img, glow_img)

    d = ImageDraw.Draw(img)

    # --- segments ---
    for i in range(SEGMENTS):
        t = (i + 0.5) / SEGMENTS
        a0, a1 = seg_angles(i)
        if t <= lit:
            col = heat_color(t)
        else:
            col = track_only_color or TRACK
        if tinted:
            col = gray(col)
        d.polygon(slanted_segment(cx, cy, r_out, r_in, a0, a1, skew_deg=2.2), fill=col + (255,))

    # --- needle: tapered blade from hub toward the arc ---
    na = math.radians(ARC_START_DEG + ARC_SWEEP_DEG * needle_frac)
    tip_r = r_in + stroke * 0.35
    tail_r = S * 0.07
    half_w = S * 0.032
    nx, ny = math.cos(na), math.sin(na)
    px, py = -ny, nx
    tip = (cx + nx * tip_r, cy + ny * tip_r)
    base_l = (cx + px * half_w, cy + py * half_w)
    base_r = (cx - px * half_w, cy - py * half_w)
    tail = (cx - nx * tail_r, cy - ny * tail_r)
    needle_col = WHITE
    d.polygon([tip, base_l, tail, base_r], fill=needle_col + (255,))

    # --- hub ---
    hub_r = S * 0.062
    ring = REDLINE if not tinted else gray(REDLINE)
    d.ellipse([cx - hub_r, cy - hub_r, cx + hub_r, cy + hub_r], fill=ring + (255,))
    inner = hub_r * 0.55
    d.ellipse([cx - inner, cy - inner, cx + inner, cy + inner], fill=CARBON + (255,))

    mark = img.resize((size, size), Image.LANCZOS)

    if not background:
        return mark

    # --- background: carbon with a soft lift behind the gauge + faint diagonal speed lines ---
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32) / size
    dist = np.sqrt((xx - 0.5) ** 2 + (yy - 0.52) ** 2)
    t = np.clip(1.0 - dist / 0.62, 0, 1) ** 1.6
    base = np.array(CARBON, np.float32)
    lift = np.array(CARBON_LIFT, np.float32)
    bg = base + (lift - base) * t[..., None]
    # diagonal hairlines at ~-20deg, very faint (texture, disappears at small sizes by design)
    phase = (xx * 0.94 + yy * 0.34) * size / max(size / 64.0, 1.0)
    lines = (np.mod(phase, 6.0) < 0.6).astype(np.float32) * 3.0
    bg = np.clip(bg + lines[..., None] * t[..., None], 0, 255)
    if tinted:
        g = bg.mean(axis=2, keepdims=True)
        bg = np.repeat(g, 3, axis=2)
    bg_img = Image.fromarray(bg.astype(np.uint8)).convert("RGBA")

    # three slanted speed streaks under the gauge (motion cue)
    S2 = size * SS
    streaks = Image.new("RGBA", (S2, S2), (0, 0, 0, 0))
    sd = ImageDraw.Draw(streaks)
    # stacked in the open bottom of the arc, right-aligned, shortening as they trail off
    for k, (y, x0, x1, a) in enumerate([(0.745, 0.415, 0.625, 255), (0.795, 0.455, 0.625, 170),
                                         (0.845, 0.495, 0.625, 95)]):
        h = S2 * 0.016
        skew = S2 * 0.028
        X0, X1, Y = S2 * x0, S2 * x1, S2 * y
        col = REDLINE if not tinted else gray(REDLINE)
        sd.polygon([(X0 + skew, Y - h), (X1 + skew, Y - h), (X1, Y + h), (X0, Y + h)], fill=col + (a,))
    streaks = streaks.resize((size, size), Image.LANCZOS)

    out = Image.alpha_composite(bg_img, streaks)
    out = Image.alpha_composite(out, mark)
    return out.convert("RGB")


def write(img: Image.Image, path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    img.save(path, "PNG", optimize=True)
    print(f"wrote {path.relative_to(ROOT)}  {img.size} {img.mode}")


def icon_preview(icon: Image.Image, dark: Image.Image, tinted: Image.Image) -> Image.Image:
    """1024 hero + iOS-masked tiles at 180/120/60 px on a wallpaper-ish background."""
    W, H = 1700, 1100
    sheet = Image.new("RGB", (W, H), (28, 30, 36))
    # wallpaper gradient
    yy = np.linspace(0, 1, H, dtype=np.float32)[:, None]
    xx = np.linspace(0, 1, W, dtype=np.float32)[None, :]
    ones = np.ones((H, W), np.float32)
    g = np.stack([(40 + 30 * yy + 10 * xx) * ones, (44 + 18 * yy) * ones, (70 - 20 * yy + 10 * xx) * ones], axis=2)
    sheet = Image.fromarray(np.clip(g, 0, 255).astype(np.uint8))

    def masked(img, px):
        im = img.resize((px, px), Image.LANCZOS)
        m = Image.new("L", (px * 4, px * 4), 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, px * 4 - 1, px * 4 - 1], radius=int(px * 4 * 0.2237), fill=255)
        m = m.resize((px, px), Image.LANCZOS)
        tile = Image.new("RGBA", (px, px))
        tile.paste(im, (0, 0))
        tile.putalpha(m)
        return tile

    hero = masked(icon, 900)
    sheet.paste(hero, (60, 100), hero)
    x = 1020
    for img, label_y in ((icon, 100), (dark, 420), (tinted, 740)):
        y = label_y
        xx0 = x
        for px in (180, 120, 60):
            t = masked(img, px)
            sheet.paste(t, (xx0, y + (180 - px) // 2), t)
            xx0 += px + 40
    return sheet


def main():
    icon = draw_mark(1024, lit=1.0)
    dark = draw_mark(1024, lit=1.0)  # same art: already a dark icon; kept explicit for the dark slot
    tinted = draw_mark(1024, lit=1.0, tinted=True, glow=False)

    for im in (icon, dark, tinted):
        assert im.mode == "RGB", "app icon must not carry alpha"

    iconset = ASSETS / "AppIcon.appiconset"
    write(icon, iconset / "AppIcon-1024.png")
    write(dark, iconset / "AppIcon-1024-dark.png")
    write(tinted, iconset / "AppIcon-1024-tinted.png")

    # Launch logo: the mark at rest (unlit track, needle at zero), transparent background.
    # Shown at 1x point size 200x200, centered, over LaunchBackground (= CARBON).
    for scale in (1, 2, 3):
        logo = draw_mark(200 * scale, lit=0.0, background=False, needle_frac=0.0, glow=False)
        write(logo, ASSETS / "LaunchLogo.imageset" / f"LaunchLogo@{scale}x.png")

    DESIGN.mkdir(parents=True, exist_ok=True)
    write(icon_preview(icon, dark, tinted), DESIGN / "icon-preview.png")


if __name__ == "__main__":
    main()
