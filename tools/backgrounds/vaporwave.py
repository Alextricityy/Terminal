"""Generate the Vaporwave background: themes/backgrounds/vaporwave.gif and .png.

A dusk-violet sky, a striped neon sun, palm silhouettes and an aqua/pink
grid floor that scrolls towards the viewer. The animation loops seamlessly:
over the 40 frames the grid advances by exactly one line spacing, and every
other moving part (star twinkle) completes a whole number of cycles, so
frame 40 would be identical to frame 0.

The scene is drawn in vivid neon, then graded (see grade()) so nothing is
glaring, keeping hue and saturation. Terminal shows it at the theme's
background opacity (themes/vaporwave.json, about a third), blended over the
near-black scheme background: that scrim keeps the art behind text as
atmosphere, and the terminal shader's dark text shadow
(terminal/neon.hlsli) does the rest. Over near-black, a low opacity darkens
colours without greying them, which is why the sun avoids yellow and orange
(they turn olive and brown when darkened).

    python -m pip install -r tools/backgrounds/requirements.txt
    python tools/backgrounds/vaporwave.py

Output size and timing match the Outrun background: 960x540, 40 frames of
60 ms each. Everything is drawn at 2x and downsampled, for antialiasing.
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
HORIZON = 0.60              # horizon height, as a fraction of H

OUT = Path(__file__).resolve().parents[2] / "themes" / "backgrounds"

# Neon palette, before grading. Magenta, violet and blue keep their colour
# when darkened; yellow and orange turn olive and brown, so the sun avoids them.
NIGHT = (0x19, 0x12, 0x2A)
PINK = (0xFF, 0x3C, 0xAC)
ROSE = (0xFF, 0x7A, 0xC8)
VIOLET = (0xB0, 0x48, 0xFF)
# The sun, top to horizon. Fully saturated: a pastel darkened looks grey.
SUN = [(0.0, (0xFF, 0x2E, 0x8C)), (0.5, (0xF0, 0x1E, 0xC8)), (1.0, (0x8C, 0x2C, 0xFF))]
AQUA = (0x2C, 0xD2, 0xFF)
SILHOUETTE = (0x12, 0x0B, 0x22)

# Grading: luminance is scaled so that the sun's brightest colour lands at
# MAX_LUMINANCE (relative luminance, 0 to 1) and anything brighter is clipped
# to it, so nothing in the scene is glaring. Hue and saturation are kept.
# Below 1, GAMMA lifts the darks; at 1 the sky keeps its full difference from
# the sun, which is what makes the sun stand out. tools/Test-Contrast.ps1
# checks text over the result, under the shader's text shadow.
MAX_LUMINANCE = 0.22
GAMMA = 0.85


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


# --------------------------------------------------------------------- sky ---

def draw_sky(w: int, h: int, horizon: int) -> Image.Image:
    sky = Image.new("RGB", (w, h), NIGHT)
    d = ImageDraw.Draw(sky)
    stops = [
        (0.00, (0x12, 0x0A, 0x2C)),
        (0.45, (0x2A, 0x12, 0x5C)),
        (0.75, (0x58, 0x18, 0x88)),
        (0.92, (0x96, 0x22, 0x96)),
        (1.00, (0xD0, 0x30, 0x9C)),
    ]
    for y in range(horizon):
        d.line([(0, y), (w, y)], fill=gradient(stops, y / horizon))
    # floor: dark, lifting slightly towards the viewer
    for y in range(horizon, h):
        t = (y - horizon) / (h - horizon)
        d.line([(0, y), (w, y)], fill=mix((0x1C, 0x10, 0x33), (0x12, 0x0A, 0x22), t))
    return sky


def star_field(w: int, horizon: int, count: int = 90, seed: int = 95) -> list[tuple]:
    rng = random.Random(seed)
    stars = []
    for _ in range(count):
        x = rng.uniform(0, w)
        y = rng.uniform(0, horizon * 0.78) ** 1.15 / (horizon * 0.78) ** 0.15
        size = rng.choice([1, 1, 1, 2]) * SS * 0.6
        cycles = rng.choice([1, 2])          # whole cycles per loop: seamless
        phase = rng.uniform(0, math.tau)
        colour = rng.choice([(255, 255, 255), ROSE, AQUA, VIOLET])
        stars.append((x, y, size, cycles, phase, colour))
    return stars


def draw_stars(img: Image.Image, stars: list[tuple], frame: int) -> None:
    d = ImageDraw.Draw(img)
    for x, y, size, cycles, phase, colour in stars:
        twinkle = 0.55 + 0.45 * math.sin(math.tau * cycles * frame / FRAMES + phase)
        base = img.getpixel((int(x), int(y)))
        c = mix(base, colour, 0.35 + 0.55 * twinkle)
        d.ellipse([x - size, y - size, x + size, y + size], fill=c)


# --------------------------------------------------------------------- sun ---

def draw_sun(img: Image.Image, cx: int, cy: int, r: int, horizon: int) -> None:
    """A striped sun: hot pink at the top, through magenta, to violet at the horizon."""
    sun = Image.new("RGB", img.size, (0, 0, 0))
    mask = Image.new("L", img.size, 0)
    sd, md = ImageDraw.Draw(sun), ImageDraw.Draw(mask)
    for y in range(cy - r, cy + r + 1):
        sd.line([(cx - r, y), (cx + r, y)], fill=gradient(SUN, (y - (cy - r)) / (2 * r)))
    md.ellipse([cx - r, cy - r, cx + r, cy + r], fill=255)

    # Slits in the lower half, getting thicker towards the horizon.
    top = cy - r * 0.05
    gap_y, k = top, 0
    while gap_y < cy + r:
        thickness = (2 + k * 1.6) * SS
        md.rectangle([cx - r - 2, gap_y, cx + r + 2, gap_y + thickness], fill=0)
        gap_y += thickness + (16 - k * 1.2) * SS
        k += 1
    # nothing below the horizon
    md.rectangle([0, horizon, img.width, img.height], fill=0)

    # soft halo behind the disc
    halo = Image.new("L", img.size, 0)
    ImageDraw.Draw(halo).ellipse([cx - r * 1.25, cy - r * 1.25, cx + r * 1.25, cy + r * 1.25], fill=90)
    halo = halo.filter(ImageFilter.GaussianBlur(r * 0.35))
    ImageDraw.Draw(halo).rectangle([0, horizon, img.width, img.height], fill=0)
    img.paste(Image.new("RGB", img.size, PINK), (0, 0), halo)

    img.paste(sun, (0, 0), mask)


# ------------------------------------------------------------------- palms ---

def bezier(p0, p1, p2, steps: int = 24):
    for i in range(steps + 1):
        t = i / steps
        yield (
            (1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t ** 2 * p2[0],
            (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t ** 2 * p2[1],
        )


def outline(points: list[tuple], width_at) -> list[tuple]:
    """Outline polygon of a stroke along points; width_at(t) is its width at t, 0 (start) to 1 (end)."""
    left, right = [], []
    n = len(points)
    for i, (x, y) in enumerate(points):
        x2, y2 = points[min(i + 1, n - 1)]
        x1, y1 = points[max(i - 1, 0)]
        dx, dy = x2 - x1, y2 - y1
        length = math.hypot(dx, dy) or 1
        nx, ny = -dy / length, dx / length
        half = width_at(i / (n - 1)) / 2
        left.append((x + nx * half, y + ny * half))
        right.append((x - nx * half, y - ny * half))
    return left + right[::-1]


def tapered(points: list[tuple], w0: float, w1: float) -> list[tuple]:
    """A stroke w0 wide at the start, w1 at the end."""
    return outline(points, lambda t: lerp(w0, w1, t))


def leaf(points: list[tuple], width: float) -> list[tuple]:
    """A frond: thin at the stem, widest about a third of the way out, pointed at the tip."""
    return outline(points, lambda t: width * math.sin(math.pi * t ** 0.7))


def draw_palm(d: ImageDraw.ImageDraw, base: tuple, height: float, lean: float, scale: float) -> None:
    bx, by = base
    top = (bx + lean * height, by - height)
    ctrl = (bx + lean * height * 0.15, by - height * 0.55)
    trunk = list(bezier(base, ctrl, top, 30))
    d.polygon(tapered(trunk, 26 * scale, 12 * scale), fill=SILHOUETTE)

    # trunk rings
    for x, y in trunk[2:-2:2]:
        d.line([(x - 9 * scale, y), (x + 9 * scale, y + 3 * scale)], fill=(0x1C, 0x12, 0x30), width=max(1, int(2 * scale)))

    # fronds: angle (degrees, 0 = right), length, droop
    tx, ty = top
    fronds = [(-170, 1.00, 0.55), (-140, 0.85, 0.35), (-110, 0.70, 0.20), (-75, 0.62, 0.15),
              (-40, 0.80, 0.30), (-10, 1.00, 0.50), (15, 0.90, 0.75), (165, 0.90, 0.75)]
    for angle, length, droop in fronds:
        a = math.radians(angle)
        reach = 170 * scale * length
        end = (tx + math.cos(a) * reach, ty + math.sin(a) * reach + droop * reach * 0.9)
        mid = (tx + math.cos(a) * reach * 0.55, ty + math.sin(a) * reach * 0.55 - reach * 0.18)
        d.polygon(leaf(list(bezier(top, mid, end, 28)), 44 * scale), fill=SILHOUETTE)
    d.ellipse([tx - 12 * scale, ty - 9 * scale, tx + 12 * scale, ty + 11 * scale], fill=SILHOUETTE)


# -------------------------------------------------------------------- grid ---

@functools.cache
def haze_mask(w: int, h: int, horizon: int) -> Image.Image:
    """Alpha that fades the grid towards the horizon. The same every frame, so built once."""
    haze = Image.new("L", (w, h), 255)
    hd = ImageDraw.Draw(haze)
    depth = h - horizon
    for y in range(horizon, h):
        t = min(1.0, (y - horizon) / (depth * 0.45))
        hd.line([(0, y), (w, y)], fill=round(255 * (0.35 + 0.65 * t)))
    return haze


def draw_grid(w: int, h: int, horizon: int, frame: int) -> Image.Image:
    """The floor grid on a transparent layer, with glow."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx = w / 2
    depth = h - horizon
    line_w = max(1, round(1.2 * SS))

    # Horizontal lines: y = horizon + depth * K / z. z steps by 1 per line and
    # the whole set moves 1/FRAMES of a step per frame, so one loop = one step.
    K, z_near = 0.9, 0.9
    offset = frame / FRAMES
    for i in range(0, 60):
        z = z_near + i - offset
        if z <= 0.05:
            continue
        y = horizon + depth * K / z
        if y > h + 2 or y < horizon + 1:
            continue
        fade = min(1.0, (y - horizon) / (depth * 0.35))
        alpha = round(255 * (0.55 + 0.45 * fade))
        d.line([(0, y), (w, y)], fill=PINK + (alpha,), width=max(1, round(1.8 * SS)))

    # Vertical lines from the vanishing point.
    spread = w * 1.15
    for i in range(-16, 17):
        x_bottom = cx + i * spread / 16 * 1.6
        d.line([(cx + i * 3 * SS, horizon), (x_bottom, h)], fill=AQUA + (200,), width=line_w)

    # Fade everything towards the horizon haze.
    layer.putalpha(ImageChops.multiply(layer.getchannel("A"), haze_mask(w, h, horizon)))

    glow = layer.filter(ImageFilter.GaussianBlur(5 * SS))
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out = Image.alpha_composite(out, glow)
    out = Image.alpha_composite(out, glow)
    return Image.alpha_composite(out, layer)


# ------------------------------------------------------------------- grade ---

def _linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _srgb(c: float) -> float:
    return c * 12.92 if c <= 0.0031308 else 1.055 * c ** (1 / 2.4) - 0.055


def _luminance(lin: list[float]) -> float:
    return 0.2126 * lin[0] + 0.7152 * lin[1] + 0.0722 * lin[2]


def _grade_colour(r: float, g: float, b: float) -> tuple:
    lin = [_linear(c) for c in (r, g, b)]
    lum = _luminance(lin)
    if lum <= 1e-6:
        return r, g, b
    target = MAX_LUMINANCE * min(1.0, lum / SUN_LUMINANCE) ** GAMMA
    return tuple(_srgb(min(1.0, c * target / lum)) for c in lin)


# The brightest sun colour, linear. Constant, so not worked out per LUT entry.
SUN_LUMINANCE = max(_luminance([_linear(c / 255) for c in colour]) for _, colour in SUN)
GRADE = ImageFilter.Color3DLUT.generate(33, _grade_colour)


def grade(img: Image.Image) -> Image.Image:
    """Darken to the shown brightness, keeping hue and saturation."""
    return img.filter(GRADE)


# ------------------------------------------------------------------- frame ---

def horizon_glow(w: int, h: int, horizon: int) -> Image.Image:
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rectangle([0, horizon - 3 * SS, w, horizon + 3 * SS], fill=PINK + (200,))
    return layer.filter(ImageFilter.GaussianBlur(10 * SS))


def scanlines(w: int, h: int) -> Image.Image:
    """Faint VHS scanlines: every third row darkened."""
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for y in range(0, h, 3 * SS):
        d.rectangle([0, y, w, y + SS - 1], fill=(0, 0, 0, 34))
    return layer


def main() -> None:
    w, h = W * SS, H * SS
    horizon = round(H * HORIZON) * SS

    still = draw_sky(w, h, horizon)
    stars = star_field(w, horizon)
    draw_sun(still, w // 2, horizon - round(70 * SS), round(150 * SS), horizon)

    palms = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    pd = ImageDraw.Draw(palms)
    draw_palm(pd, (w * 0.06, h + 20 * SS), h * 0.70, 0.22, 1.10 * SS)
    draw_palm(pd, (w * 0.16, h + 20 * SS), h * 0.47, 0.05, 0.75 * SS)
    draw_palm(pd, (w * 0.94, h + 20 * SS), h * 0.64, -0.25, 1.00 * SS)
    draw_palm(pd, (w * 0.86, h + 20 * SS), h * 0.38, -0.02, 0.65 * SS)
    glow_line = horizon_glow(w, h, horizon)
    lines = scanlines(w, h)

    frames = []
    for f in range(FRAMES):
        img = still.copy()
        draw_stars(img, stars, f)
        img = img.convert("RGBA")
        img = Image.alpha_composite(img, draw_grid(w, h, horizon, f))
        img = Image.alpha_composite(img, glow_line)
        img = Image.alpha_composite(img, palms)
        img = Image.alpha_composite(img, lines)
        frames.append(grade(img.convert("RGB").resize((W, H), Image.Resampling.LANCZOS)))
        print(f"\rframe {f + 1}/{FRAMES}", end="", flush=True)
    print()

    OUT.mkdir(parents=True, exist_ok=True)
    frames[0].save(OUT / "vaporwave.png", optimize=True)

    # One palette for every frame, built from a sample of frames, and no
    # dithering: per-frame palettes or error diffusion make static areas
    # shimmer from frame to frame.
    sample = Image.new("RGB", (W, H * 4))
    for i, f in enumerate(range(0, FRAMES, FRAMES // 4)):
        sample.paste(frames[f], (0, H * i))
    palette = sample.quantize(colors=256, method=Image.Quantize.MEDIANCUT)
    gif = [fr.quantize(palette=palette, dither=Image.Dither.NONE) for fr in frames]
    gif[0].save(OUT / "vaporwave.gif", save_all=True, append_images=gif[1:],
                duration=FRAME_MS, loop=0, optimize=False, disposal=1)
    print(f"wrote {OUT / 'vaporwave.gif'} and {OUT / 'vaporwave.png'}")


if __name__ == "__main__":
    main()
