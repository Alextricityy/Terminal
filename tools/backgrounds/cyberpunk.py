"""Generate the Cyberpunk background: themes/backgrounds/cyberpunk.gif and .png.

A CRT-dark night: a near-black sky with stars and twinkling sparkles, a
striped magenta sun, low-poly wireframe mountains in electric cyan, and an
acid-green grid floor that scrolls towards the viewer. The scene is mostly
dark, so the theme's bright neon text stands out against it, and the bright
parts are thin lines and the sun.

The animation loops seamlessly: over the FRAMES frames the grid advances by
exactly one line spacing, and every other moving part (star and sparkle
twinkle) completes a whole number of cycles, so the frame after the last
would be identical to the first.

The scene is drawn, then graded (see grade()) so nothing is brighter than
MAX_LUMINANCE. Terminal shows it at the theme's background opacity
(themes/cyberpunk.json), blended over the near-black scheme background, and
the terminal shader draws a dark shadow behind text (terminal/neon.hlsli).
tools/Test-Contrast.ps1 checks every text colour against the brightest area
of the result.

    python -m pip install -r tools/backgrounds/requirements.txt
    python tools/backgrounds/cyberpunk.py

1280x720, 40 frames of 60 ms each. Everything is drawn at 2x and
downsampled, for antialiasing.
"""

from __future__ import annotations

import functools
import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

W, H = 1280, 720
SS = 2                      # supersampling factor
FRAMES = 40
FRAME_MS = 60
HORIZON = 0.60              # horizon height, as a fraction of H

OUT = Path(__file__).resolve().parents[2] / "themes" / "backgrounds"

# Palette. The neon colours are the theme's own (themes/cyberpunk.json).
NIGHT = (0x05, 0x08, 0x12)
MAGENTA = (0xFF, 0x00, 0xA8)
PINK = (0xFF, 0x5C, 0xC8)
VIOLET = (0x8A, 0x4D, 0xFF)
BLUE = (0x00, 0x6E, 0xFF)       # mountain lines at the base, fading up to CYAN at the ridges
CYAN = (0x00, 0xE5, 0xFF)
GREEN = (0x00, 0xFF, 0x66)      # the grid floor
GREEN_FAR = (0x00, 0x8C, 0x5A)  # grid lines near the horizon
WHITE = (0xFF, 0xFF, 0xFF)
MOUNTAIN = (0x04, 0x08, 0x14)   # the mountains' fill, so they hide the sun and sky behind them
# The sun, top to horizon.
SUN = [(0.0, (0xFF, 0x2E, 0xB8)), (0.55, (0xFF, 0x00, 0xA8)), (1.0, (0x8A, 0x1C, 0xFF))]

# Grading: anything brighter than MAX_LUMINANCE (relative luminance, 0 to 1)
# is scaled down to it, keeping hue and saturation. The scene is dark, so
# only the sun and the brightest lines are affected.
MAX_LUMINANCE = 0.30


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def mix(c1: tuple, c2: tuple, t: float) -> tuple:
    return tuple(round(lerp(a, b, t)) for a, b in zip(c1, c2))


def gradient(stops: list[tuple[float, tuple]], t: float) -> tuple:
    """Colour at t in [0, 1] along a list of (position, colour) stops."""
    for (p0, c0), (p1, c1) in zip(stops, stops[1:]):
        if t <= p1:
            return mix(c0, c1, (t - p0) / (p1 - p0) if p1 > p0 else 0)
    return stops[-1][1]


def glow(layer: Image.Image, radius: float, passes: int = 2) -> Image.Image:
    """The layer over its own blurred copies: neon lines."""
    blur = layer.filter(ImageFilter.GaussianBlur(radius))
    out = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    for _ in range(passes):
        out = Image.alpha_composite(out, blur)
    return Image.alpha_composite(out, layer)


# --------------------------------------------------------------------- sky ---

def draw_sky(w: int, h: int, horizon: int) -> Image.Image:
    sky = Image.new("RGB", (w, h), NIGHT)
    d = ImageDraw.Draw(sky)
    stops = [
        (0.00, (0x02, 0x04, 0x0C)),
        (0.55, (0x05, 0x0A, 0x1C)),
        (0.82, (0x0A, 0x10, 0x2E)),
        (0.95, (0x26, 0x0A, 0x40)),
        (1.00, (0x4A, 0x08, 0x50)),
    ]
    for y in range(horizon):
        d.line([(0, y), (w, y)], fill=gradient(stops, y / horizon))
    for y in range(horizon, h):
        t = (y - horizon) / (h - horizon)
        d.line([(0, y), (w, y)], fill=mix((0x04, 0x10, 0x14), (0x02, 0x05, 0x0A), t ** 0.6))
    return sky


def clear_of_sun(x: float, y: float, sun: tuple) -> bool:
    cx, cy, r = sun
    return math.hypot(x - cx, y - cy) > r * 1.12


def star_field(w: int, horizon: int, sun: tuple, count: int = 170, seed: int = 85) -> list[tuple]:
    rng = random.Random(seed)
    stars = []
    while len(stars) < count:
        x = rng.uniform(0, w)
        y = rng.uniform(0, horizon * 0.92) ** 1.2 / (horizon * 0.92) ** 0.2
        if not clear_of_sun(x, y, sun):
            continue
        size = rng.choice([0.6, 0.6, 0.8, 1.1]) * SS
        cycles = rng.choice([1, 2])          # whole cycles per loop: seamless
        phase = rng.uniform(0, math.tau)
        colour = rng.choice([WHITE, WHITE, CYAN, GREEN, PINK])
        stars.append((x, y, size, cycles, phase, colour))
    return stars


def sparkle_field(w: int, horizon: int, sun: tuple, count: int = 14, seed: int = 95) -> list[tuple]:
    """Four-pointed sparkles, fewer and larger than stars."""
    rng = random.Random(seed)
    sparkles = []
    while len(sparkles) < count:
        x, y = rng.uniform(w * 0.03, w * 0.97), rng.uniform(horizon * 0.05, horizon * 0.7)
        if clear_of_sun(x, y, sun):
            sparkles.append((x, y, rng.uniform(5, 9) * SS, rng.choice([1, 2]), rng.uniform(0, math.tau),
                             rng.choice([WHITE, CYAN, GREEN])))
    return sparkles


def draw_stars(img: Image.Image, stars: list[tuple], sparkles: list[tuple], frame: int) -> None:
    d = ImageDraw.Draw(img)
    for x, y, size, cycles, phase, colour in stars:
        twinkle = 0.5 + 0.5 * math.sin(math.tau * cycles * frame / FRAMES + phase)
        base = img.getpixel((int(x), int(y)))
        d.ellipse([x - size, y - size, x + size, y + size], fill=mix(base, colour, 0.35 + 0.6 * twinkle))
    for x, y, size, cycles, phase, colour in sparkles:
        twinkle = 0.5 + 0.5 * math.sin(math.tau * cycles * frame / FRAMES + phase)
        r = size * (0.55 + 0.45 * twinkle)
        k = r * 0.16
        base = img.getpixel((int(x), int(y)))
        c = mix(base, colour, 0.45 + 0.55 * twinkle)
        d.polygon([(x, y - r), (x + k, y - k), (x + r, y), (x + k, y + k),
                   (x, y + r), (x - k, y + k), (x - r, y), (x - k, y - k)], fill=c)


# --------------------------------------------------------------------- sun ---

def draw_sun(img: Image.Image, cx: int, cy: int, r: int, horizon: int) -> None:
    """A striped sun: hot pink at the top, through magenta, to violet at the horizon."""
    sun = Image.new("RGB", img.size, (0, 0, 0))
    mask = Image.new("L", img.size, 0)
    sd, md = ImageDraw.Draw(sun), ImageDraw.Draw(mask)
    for y in range(cy - r, cy + r + 1):
        sd.line([(cx - r, y), (cx + r, y)], fill=gradient(SUN, (y - (cy - r)) / (2 * r)))
    md.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)

    # Slits in the lower half, thicker towards the horizon.
    gap_y, k = cy - r * 0.02, 0
    while gap_y < cy + r:
        thickness = (2 + k * 1.7) * SS
        md.rectangle([cx - r - 2, gap_y, cx + r + 2, gap_y + thickness], fill=0)
        gap_y += thickness + (15 - k * 1.3) * SS
        k += 1
    # Fine CRT lines across the whole disc (darkening it, so only inside it).
    stripes = Image.new("L", img.size, 255)
    sd2 = ImageDraw.Draw(stripes)
    for y in range(cy - r, cy + r, 4 * SS):
        sd2.rectangle([cx - r - 2, y, cx + r + 2, y + SS - 1], fill=150)
    mask = ImageChops.darker(mask, stripes)
    md = ImageDraw.Draw(mask)
    md.rectangle([0, horizon, img.width, img.height], fill=0)

    halo = Image.new("L", img.size, 0)
    ImageDraw.Draw(halo).ellipse([cx - r * 1.35, cy - r * 1.35, cx + r * 1.35, cy + r * 1.35], fill=80)
    halo = halo.filter(ImageFilter.GaussianBlur(r * 0.4))
    ImageDraw.Draw(halo).rectangle([0, horizon, img.width, img.height], fill=0)
    img.paste(Image.new("RGB", img.size, MAGENTA), (0, 0), halo)
    img.paste(sun, (0, 0), mask)


# --------------------------------------------------------------- mountains ---

def ridge(x0: float, x1: float, horizon: float, peaks: list[tuple[float, float, float]], steps: int) -> list[tuple]:
    """A ridge line from x0 to x1: the horizon plus a sum of sharp peaks (position 0-1, height px, width 0-1)."""
    pts = []
    for i in range(steps + 1):
        t = i / steps
        lift = 0.0
        for p, height, width in peaks:
            lift = max(lift, height * max(0.0, 1 - abs(t - p) / width) ** 1.3)
        pts.append((lerp(x0, x1, t), horizon - lift))
    return pts


def draw_range(w: int, h: int, horizon: int, x0: float, x1: float,
               peaks: list[tuple[float, float, float]], seed: int) -> Image.Image:
    """A low-poly wireframe range: a dark fill, then a triangle mesh of glowing blue lines.

    Rows run from the base (the horizon) up to the ridge, so they follow its
    shape like contour lines; jittered points make the faces irregular, and
    diagonals split each quad into two triangles. Lines are brightest near
    the ridge and fade towards the base.
    """
    rng = random.Random(seed)
    cols, rows = 22, 7
    top = ridge(x0, x1, horizon, peaks, cols)
    fill = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(fill).polygon(top + [(x1, horizon), (x0, horizon)], fill=MOUNTAIN + (255,))

    # Mesh points: row 0 is the base, row `rows` is the ridge.
    grid = []
    for j in range(rows + 1):
        t = j / rows
        row = []
        for i, (x, y) in enumerate(top):
            jitter_x = rng.uniform(-0.35, 0.35) * (x1 - x0) / cols if 0 < i < cols and 0 < j < rows else 0
            jitter_y = rng.uniform(-0.25, 0.25) * (horizon - y) / rows if 0 < j < rows else 0
            row.append((x + jitter_x, lerp(horizon, y, t ** 0.85) + jitter_y))
        grid.append(row)

    lines = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(lines)
    width = max(1, round(0.9 * SS))
    for j in range(rows + 1):
        bright = 0.25 + 0.75 * (j / rows) ** 1.5
        colour = mix(BLUE, CYAN, (j / rows) ** 2) + (round(255 * bright),)
        for i in range(cols):
            d.line([grid[j][i], grid[j][i + 1]], fill=colour, width=width if j < rows else width + SS)
            if j < rows:
                d.line([grid[j][i], grid[j + 1][i]], fill=colour, width=width)
                diag = (grid[j][i], grid[j + 1][i + 1]) if (i + j) % 2 else (grid[j][i + 1], grid[j + 1][i])
                d.line(list(diag), fill=colour, width=width)
    lines.putalpha(ImageChops.multiply(lines.getchannel("A"), fill.getchannel("A")))
    return Image.alpha_composite(fill, glow(lines, 3 * SS))


# -------------------------------------------------------------------- grid ---

@functools.cache
def haze_mask(w: int, h: int, horizon: int) -> Image.Image:
    """Alpha that fades the grid towards the horizon. The same every frame, so built once."""
    haze = Image.new("L", (w, h), 255)
    hd = ImageDraw.Draw(haze)
    depth = h - horizon
    for y in range(horizon, h):
        t = min(1.0, (y - horizon) / (depth * 0.5))
        hd.line([(0, y), (w, y)], fill=round(255 * (0.25 + 0.75 * t)))
    return haze


def draw_grid(w: int, h: int, horizon: int, frame: int) -> Image.Image:
    """The floor grid on a transparent layer, with glow."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = w / 2
    depth = h - horizon

    # Horizontal lines: y = horizon + depth * K / z. z steps by 1 per line and
    # the whole set moves 1/FRAMES of a step per frame, so one loop = one step.
    K, z_near = 0.9, 0.9
    offset = frame / FRAMES
    for i in range(0, 70):
        z = z_near + i - offset
        if z <= 0.05:
            continue
        y = horizon + depth * K / z
        if y > h + 2 or y < horizon + 1:
            continue
        near = min(1.0, (y - horizon) / depth)
        d.line([(0, y), (w, y)], fill=mix(GREEN_FAR, GREEN, near) + (235,), width=max(1, round((0.8 + 1.4 * near) * SS)))

    # Lines from the vanishing point.
    spread = w * 1.15
    for i in range(-20, 21):
        x_bottom = cx + i * spread / 20 * 1.6
        d.line([(cx + i * 2.5 * SS, horizon), (x_bottom, h)], fill=GREEN + (190,), width=max(1, round(1.1 * SS)))

    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), haze_mask(w, h, horizon)))
    return glow(layer, 5 * SS)


# ------------------------------------------------------------------- grade ---

def _linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _srgb(c: float) -> float:
    return c * 12.92 if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def _grade_colour(r: float, g: float, b: float) -> tuple:
    lin = [_linear(c) for c in (r, g, b)]
    lum = 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]
    if lum <= MAX_LUMINANCE:
        return r, g, b
    return tuple(_srgb(c * MAX_LUMINANCE / lum) for c in lin)


GRADE = ImageFilter.Color3DLUT.generate(33, _grade_colour)


def grade(img: Image.Image) -> Image.Image:
    """Cap the brightness, keeping hue and saturation."""
    return img.filter(GRADE)


# ------------------------------------------------------------------- frame ---

def horizon_glow(w: int, h: int, horizon: int) -> Image.Image:
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rectangle([0, horizon - 2 * SS, w, horizon + 2 * SS], fill=MAGENTA + (220,))
    return glow(layer, 9 * SS, 3)


@functools.cache
def crt(w: int, h: int) -> Image.Image:
    """Faint scanlines (every third row) and a vignette that darkens the corners."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for y in range(0, h, 3 * SS):
        d.rectangle([0, y, w, y + SS - 1], fill=(0, 0, 0, 40))
    small = Image.new("L", (64, 36), 0)
    for y in range(36):
        for x in range(64):
            dx, dy = (x - 31.5) / 32, (y - 17.5) / 18
            small.putpixel((x, y), round(255 * min(1.0, max(0.0, (dx * dx + dy * dy - 0.45) / 1.1)) * 0.75))
    vignette = Image.new("RGBA", (w, h), (0, 0, 0, 255))
    vignette.putalpha(small.resize((w, h), Image.Resampling.BICUBIC))
    return Image.alpha_composite(layer, vignette)


def main() -> None:
    w, h = W * SS, H * SS
    horizon = round(H * HORIZON) * SS

    still = draw_sky(w, h, horizon)
    sun = (w // 2, horizon - round(95 * SS), round(165 * SS))
    stars = star_field(w, horizon, sun)
    sparkles = sparkle_field(w, horizon, sun)
    draw_sun(still, *sun, horizon)

    # Ranges either side, lower in the middle so the sun shows.
    mountains = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for x0, x1, peaks, seed in [
        (-0.05, 0.47, [(0.18, 150, 0.22), (0.42, 105, 0.2), (0.70, 60, 0.25), (0.92, 28, 0.15)], 1),
        (0.53, 1.05, [(0.08, 30, 0.15), (0.30, 70, 0.22), (0.58, 120, 0.2), (0.84, 160, 0.24)], 2),
        (0.30, 0.70, [(0.25, 38, 0.3), (0.75, 34, 0.3)], 3),
    ]:
        layer = draw_range(w, h, horizon, x0 * w, x1 * w, [(p, ht * SS * H / 540, wd) for p, ht, wd in peaks], seed)
        mountains = Image.alpha_composite(mountains, layer)
    glow_line = horizon_glow(w, h, horizon)
    screen = crt(w, h)

    frames = []
    for f in range(FRAMES):
        img = still.copy()
        draw_stars(img, stars, sparkles, f)
        img = img.convert("RGBA")
        img = Image.alpha_composite(img, glow_line)
        img = Image.alpha_composite(img, mountains)
        img = Image.alpha_composite(img, draw_grid(w, h, horizon, f))
        img = Image.alpha_composite(img, screen)
        frames.append(grade(img.convert("RGB").resize((W, H), Image.Resampling.LANCZOS)))
        print(f"\rframe {f + 1}/{FRAMES}", end="", flush=True)
    print()

    OUT.mkdir(parents=True, exist_ok=True)
    frames[0].save(OUT / "cyberpunk.png", optimize=True)

    # One palette for every frame, built from a sample of frames, and no
    # dithering: per-frame palettes or error diffusion make static areas
    # shimmer from frame to frame.
    sample = Image.new("RGB", (W, H * 4))
    for i, f in enumerate(range(0, FRAMES, FRAMES // 4)):
        sample.paste(frames[f], (0, H * i))
    palette = sample.quantize(colors=256, method=Image.Quantize.MEDIANCUT)
    gif = [fr.quantize(palette=palette, dither=Image.Dither.NONE) for fr in frames]
    gif[0].save(OUT / "cyberpunk.gif", save_all=True, append_images=gif[1:],
                duration=FRAME_MS, loop=0, optimize=False, disposal=1)
    print(f"wrote {OUT / 'cyberpunk.gif'} and {OUT / 'cyberpunk.png'}")


if __name__ == "__main__":
    main()
