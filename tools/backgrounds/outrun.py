"""Generate the Outrun background: themes/backgrounds/outrun.gif and .png.

A synthwave sunset: an indigo-to-magenta sky with twinkling stars, a big
striped sun in gold, amber and coral, flat-shaded purple mountains, and a
floor grid (cyan lines from the vanishing point, magenta cross lines) that
scrolls towards the viewer.

The animation loops seamlessly: over the FRAMES frames the grid advances by
exactly one line spacing, and every star completes a whole number of
twinkle cycles, so the frame after the last would be identical to the first.

The scene is drawn, then graded (see grade()) so nothing is brighter than
MAX_LUMINANCE. Terminal shows it at the theme's background opacity
(themes/outrun.json, a quarter), blended over the near-black scheme
background, and the terminal shader draws a dark shadow behind text
(terminal/neon.hlsli). tools/Test-Contrast.ps1 checks every text colour
against the brightest area of the result.

    python -m pip install -r tools/backgrounds/requirements.txt
    python tools/backgrounds/outrun.py

960x540, 40 frames of 60 ms each. Everything is drawn at 2x and
downsampled, for antialiasing.
"""

from __future__ import annotations

import functools
import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

W, H = 960, 540
SS = 2                      # supersampling factor
FRAMES = 40
FRAME_MS = 60
HORIZON = 0.54              # horizon height, as a fraction of H

OUT = Path(__file__).resolve().parents[2] / "themes" / "backgrounds"

# Palette.
SKY = [
    (0.00, (0x0C, 0x02, 0x1E)),
    (0.30, (0x1E, 0x05, 0x33)),
    (0.55, (0x33, 0x09, 0x4A)),
    (0.78, (0x5E, 0x0E, 0x58)),
    (0.94, (0x86, 0x16, 0x66)),
    (1.00, (0x9A, 0x1C, 0x6C)),
]
FLOOR = (0x0E, 0x04, 0x20)
FLOOR_HAZE = (0x3A, 0x2E, 0x6A)  # the floor's glow just below the horizon
# The sun, top to bottom: gold, amber, coral.
SUN = [(0.0, (0xFF, 0xDC, 0x55)), (0.45, (0xFF, 0xA8, 0x5C)), (1.0, (0xFF, 0x5E, 0x7E))]
SUN_HALO = (0xFF, 0x8A, 0x5A)
MOUNTAIN_SHADE = (0x14, 0x06, 0x28)  # faces turned away from the sun
MOUNTAIN_LIT = (0x24, 0x0C, 0x40)    # faces towards it
HILLS = (0x3A, 0x0C, 0x3C)           # the low far range, tinted by the sky behind it
CYAN = (0x3D, 0xC8, 0xF0)            # lines from the vanishing point
MAGENTA = (0xF0, 0x2E, 0x8C)         # cross lines, near
BLUE_FAR = (0x4A, 0x6E, 0xB0)        # cross lines at the horizon
WHITE = (0xFF, 0xFF, 0xFF)

# Grading: anything brighter than MAX_LUMINANCE (relative luminance, 0 to 1)
# is scaled down to it, keeping hue and saturation. Only the top of the sun
# reaches it.
MAX_LUMINANCE = 0.68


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
    img = Image.new("RGB", (w, h), FLOOR)
    d = ImageDraw.Draw(img)
    for y in range(horizon):
        d.line([(0, y), (w, y)], fill=gradient(SKY, y / horizon))
    depth = h - horizon
    for y in range(horizon, h):
        t = min(1.0, (y - horizon) / (depth * 0.22))
        d.line([(0, y), (w, y)], fill=mix(FLOOR_HAZE, FLOOR, t ** 0.7))
    return img


def star_field(w: int, horizon: int, sun: tuple, count: int = 90, seed: int = 86) -> list[tuple]:
    cx, cy, r = sun
    rng = random.Random(seed)
    stars = []
    while len(stars) < count:
        x, y = rng.uniform(0, w), rng.uniform(0, horizon * 0.8) ** 1.25 / (horizon * 0.8) ** 0.25
        if math.hypot(x - cx, y - cy) < r * 1.15:
            continue
        size = rng.choice([0.5, 0.6, 0.6, 0.9]) * SS
        cycles = rng.choice([1, 2])          # whole cycles per loop: seamless
        stars.append((x, y, size, cycles, rng.uniform(0, math.tau)))
    return stars


def draw_stars(img: Image.Image, stars: list[tuple], frame: int) -> None:
    d = ImageDraw.Draw(img)
    for x, y, size, cycles, phase in stars:
        twinkle = 0.5 + 0.5 * math.sin(math.tau * cycles * frame / FRAMES + phase)
        base = img.getpixel((int(x), int(y)))
        d.ellipse([x - size, y - size, x + size, y + size], fill=mix(base, WHITE, 0.15 + 0.45 * twinkle))


# --------------------------------------------------------------------- sun ---

def draw_sun(img: Image.Image, cx: int, cy: int, r: int, horizon: int) -> None:
    """A striped sun with a soft halo, cut off at the horizon."""
    sun = Image.new("RGB", img.size, (0, 0, 0))
    mask = Image.new("L", img.size, 0)
    sd, md = ImageDraw.Draw(sun), ImageDraw.Draw(mask)
    for y in range(cy - r, cy + r + 1):
        sd.line([(cx - r, y), (cx + r, y)], fill=gradient(SUN, (y - (cy - r)) / (2 * r)))
    md.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)

    # Slits across the lower part, thicker and closer towards the horizon.
    gap_y, k = cy - r * 0.12, 0
    while gap_y < cy + r:
        thickness = (2 + k * 1.6) * SS
        md.rectangle([cx - r - 2, gap_y, cx + r + 2, gap_y + thickness], fill=0)
        gap_y += thickness + max(3, 13 - k * 2.2) * SS
        k += 1
    # Fine CRT lines across the whole disc.
    stripes = Image.new("L", img.size, 255)
    sd2 = ImageDraw.Draw(stripes)
    for y in range(cy - r, cy + r, 3 * SS):
        sd2.rectangle([cx - r - 2, y, cx + r + 2, y + SS - 1], fill=200)
    mask = ImageChops.darker(mask, stripes)
    ImageDraw.Draw(mask).rectangle([0, horizon, img.width, img.height], fill=0)

    halo = Image.new("L", img.size, 0)
    ImageDraw.Draw(halo).ellipse([cx - r * 1.2, cy - r * 1.2, cx + r * 1.12, cy + r * 1.12], fill=55)
    halo = halo.filter(ImageFilter.GaussianBlur(r * 0.12))
    ImageDraw.Draw(halo).rectangle([0, horizon, img.width, img.height], fill=0)
    img.paste(Image.new("RGB", img.size, SUN_HALO), (0, 0), halo)
    img.paste(sun, (0, 0), mask)


# --------------------------------------------------------------- mountains ---

def draw_mountains(w: int, h: int, horizon: int) -> Image.Image:
    """A low far range, then sharp peaks in front, each split into a shaded and a lit face."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    s = SS * H / 540

    # The far range: a gentle ridge across the whole width.
    pts = [(0, horizon)]
    for i in range(41):
        x = w * i / 40
        lift = (18 + 9 * math.sin(i * 0.9) + 6 * math.sin(i * 2.3 + 1.0)) * s
        pts.append((x, horizon - lift))
    pts.append((w, horizon))
    d.polygon(pts, fill=HILLS + (255,))

    # Peaks: (centre x as a fraction of the width, height px, half-width px). Front ones last.
    peaks = [(0.06, 30, 110), (0.17, 38, 95), (0.73, 34, 130), (0.95, 40, 120),
             (0.245, 56, 125), (0.405, 54, 115), (0.57, 58, 125)]
    for px, height, half in peaks:
        x, top = px * w, horizon - height * s
        left, right = x - half * s, x + half * s
        d.polygon([(left, horizon), (x, top), (x, horizon)], fill=MOUNTAIN_LIT + (255,))
        d.polygon([(x, top), (right, horizon), (x, horizon)], fill=MOUNTAIN_SHADE + (255,))
    return layer


# -------------------------------------------------------------------- grid ---

@functools.cache
def haze_mask(w: int, h: int, horizon: int) -> Image.Image:
    """Alpha that fades the grid towards the horizon. The same every frame, so built once."""
    haze = Image.new("L", (w, h), 255)
    hd = ImageDraw.Draw(haze)
    depth = h - horizon
    for y in range(horizon, h):
        t = min(1.0, (y - horizon) / (depth * 0.4))
        hd.line([(0, y), (w, y)], fill=round(255 * (0.45 + 0.55 * t)))
    return haze


@functools.cache
def ray_mask(w: int, h: int, horizon: int) -> Image.Image:
    """Alpha for the vanishing-point lines: nothing at the horizon, full strength from a third of the way down."""
    mask = Image.new("L", (w, h), 255)
    md = ImageDraw.Draw(mask)
    depth = h - horizon
    for y in range(horizon, h):
        t = min(1.0, (y - horizon) / (depth * 0.3))
        md.line([(0, y), (w, y)], fill=round(255 * t ** 1.5))
    return mask


def draw_grid(w: int, h: int, horizon: int, frame: int) -> Image.Image:
    """The floor grid on a transparent layer, with glow."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = w / 2
    depth = h - horizon

    # Cross lines: y = horizon + depth * K / z. z steps by 1 per line and the
    # whole set moves 1/FRAMES of a step per frame, so one loop = one step.
    K, z_near = 1.35, 1.2
    offset = frame / FRAMES
    for i in range(0, 80):
        z = z_near + i - offset
        if z <= 0.05:
            continue
        y = horizon + depth * K / z
        if y > h + 2 or y < horizon + 1:
            continue
        near = min(1.0, (y - horizon) / depth)
        colour = mix(BLUE_FAR, MAGENTA, min(1.0, near * 6.0))
        d.line([(0, y), (w, y)], fill=colour + (230,), width=max(1, round((0.7 + 1.3 * near) * SS)))

    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), haze_mask(w, h, horizon)))

    # Lines from the vanishing point, faded out close to the horizon, where
    # they would crowd into a solid band.
    rays = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rays)
    for i in range(-24, 25):
        rd.line([(cx, horizon), (cx + i * w * 0.11, h)], fill=CYAN + (210,), width=max(1, round(0.8 * SS)))
    rays.putalpha(ImageChops.multiply(rays.getchannel("A"), ray_mask(w, h, horizon)))
    return glow(Image.alpha_composite(layer, rays), 3 * SS)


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
    ImageDraw.Draw(layer).rectangle([0, horizon - SS, w, horizon + SS], fill=CYAN + (90,))
    return glow(layer, 8 * SS, 2)


@functools.cache
def scanlines(w: int, h: int) -> Image.Image:
    """Faint CRT lines over the whole frame, every third row."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for y in range(0, h, 3 * SS):
        d.rectangle([0, y, w, y + SS - 1], fill=(0, 0, 0, 45))
    return layer


def main() -> None:
    w, h = W * SS, H * SS
    horizon = round(H * HORIZON) * SS

    still = draw_sky(w, h, horizon)
    sun = (w // 2, horizon - round(60 * SS), round(162 * SS))
    stars = star_field(w, horizon, sun)
    draw_sun(still, *sun, horizon)
    still = Image.alpha_composite(still.convert("RGBA"), draw_mountains(w, h, horizon)).convert("RGB")
    glow_line = horizon_glow(w, h, horizon)

    frames = []
    for f in range(FRAMES):
        img = still.copy()
        draw_stars(img, stars, f)
        img = img.convert("RGBA")
        img = Image.alpha_composite(img, draw_grid(w, h, horizon, f))
        img = Image.alpha_composite(img, glow_line)
        img = Image.alpha_composite(img, scanlines(w, h))
        frames.append(grade(img.convert("RGB").resize((W, H), Image.Resampling.LANCZOS)))
        print(f"\rframe {f + 1}/{FRAMES}", end="", flush=True)
    print()

    OUT.mkdir(parents=True, exist_ok=True)
    frames[0].save(OUT / "outrun.png", optimize=True)

    # One palette for every frame, built from a sample of frames, and no
    # dithering: per-frame palettes or error diffusion make static areas
    # shimmer from frame to frame.
    sample = Image.new("RGB", (W, H * 4))
    for i, f in enumerate(range(0, FRAMES, FRAMES // 4)):
        sample.paste(frames[f], (0, H * i))
    palette = sample.quantize(colors=256, method=Image.Quantize.MEDIANCUT)
    gif = [fr.quantize(palette=palette, dither=Image.Dither.NONE) for fr in frames]
    gif[0].save(OUT / "outrun.gif", save_all=True, append_images=gif[1:],
                duration=FRAME_MS, loop=0, optimize=False, disposal=1)
    print(f"wrote {OUT / 'outrun.gif'} and {OUT / 'outrun.png'}")


if __name__ == "__main__":
    main()
