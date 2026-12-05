"""Draw antialiased VFX masks for the four instruments in stage_vfx.gd."""

from math import cos, pi, sin, tau
from pathlib import Path
from random import Random

from PIL import Image, ImageDraw


CELL = 256
OVERSAMPLE = 3
OUTPUT = Path(__file__).resolve().parents[2] / "assets/concert/vfx/strike_atlas.png"


def polar(x, y, radius, angle):
    return x + radius * cos(angle), y + radius * sin(angle)


class Mask:
    def __init__(self):
        size = CELL * OVERSAMPLE
        self.image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
        self.draw = ImageDraw.Draw(self.image)

    def polygon(self, vertices, alpha, white):
        coords = [(round(x * OVERSAMPLE), round(y * OVERSAMPLE)) for x, y in vertices]
        self.draw.polygon(coords, fill=(white, white, white, alpha))

    def stroke(self, start, end, width, alpha, white):
        coords = [tuple(round(v * OVERSAMPLE) for v in pt) for pt in (start, end)]
        self.draw.line(coords, fill=(white, white, white, alpha), width=round(width * OVERSAMPLE))

    def dots(self, center, radius, start, end, number, seed):
        rng = Random(seed)
        for i in range(number):
            a = start + (end - start) * i / max(1, number - 1)
            x, y = polar(*center, radius + rng.uniform(-4, 4), a)
            width = rng.uniform(.9, 3.6)
            self.polygon([(x, y - width), (x + width, y), (x, y + width), (x - width, y)],
                         rng.randrange(48, 164), 22)

    def save_cell(self):
        return self.image.resize((CELL, CELL), Image.Resampling.LANCZOS)


def wave_packet(mask, frequency, span, phase):
    """Thin phase traces and isolated overtones around the attack."""
    for line in range(-3, 4):
        strength = 1 - abs(line) * .22
        points = []
        for sample in range(97):
            t = sample / 96
            envelope = sin(pi * t) ** 1.6
            carrier = frequency * t * tau + phase + line * .27
            x = 128 + (t - .5) * span
            y = 128 + envelope * (sin(carrier) * (22 + 6 * abs(line)) + line * 10)
            points.append((x, y))
        for index, (a, b) in enumerate(zip(points, points[1:])):
            envelope = sin(pi * (index + .5) / 96) ** .83
            mask.stroke(a, b, 1.5 + strength, round(206 * envelope * strength), 112 + round(138 * strength))
    mask.dots((128, 128), 95, -.12, 3.08, 28, round(frequency * 11))


def guitar(mask):
    wave_packet(mask, 5.0, 206, .2)


def bass(mask):
    wave_packet(mask, 2.4, 220, -.8)


def keys(mask):
    wave_packet(mask, 7.4, 211, 1.1)


def drums(mask):
    wave_packet(mask, 4.8, 197, -1.0)


def main():
    atlas = Image.new("RGBA", (CELL * 2, CELL * 2))
    for index, draw in enumerate((guitar, bass, keys, drums)):
        mask = Mask()
        draw(mask)
        atlas.paste(mask.save_cell(), (index % 2 * CELL, index // 2 * CELL))
    atlas.save(OUTPUT, optimize=True)


if __name__ == "__main__":
    main()
