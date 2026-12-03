"""Generate all MaoFan launcher assets directly from the selected source image."""
import hashlib
import json
import re
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
EXPECTED_SHA256 = "5f5d4c0ff218c40ae80055cc8f8c72b10c87f4355b1b39e98abd1c51faf22e17"

def extend_background(image):
    """Fill only pale pixels connected to the exterior, preserving the cat."""
    n, height = image.size
    if n != height:
        raise ValueError("Expected square artwork")
    source = list(image.getdata())
    pixels = source.copy()
    mask = bytearray(n * n)
    queue = []

    def pale(index):
        r, g, b = source[index]
        return r > 210 and g > 160 and b > 145

    def red(index):
        r, g, b = source[index]
        return r > 200 and r - g > 75 and r - b > 75

    def push(index):
        if not mask[index] and pale(index):
            mask[index] = 1
            queue.append(index)

    for i in range(n):
        for index in (i, (n - 1) * n + i, i * n, i * n + n - 1):
            push(index)
    for index in queue:
        y, x = divmod(index, n)
        if x > 0:
            push(index - 1)
        if x < n - 1:
            push(index + 1)
        if y > 0:
            push(index - n)
        if y < n - 1:
            push(index + n)
    center = (n - 1) / 2
    if not 0 < len(queue) < n * n // 3:
        raise ValueError("Unexpected outer border")
    for index in queue:
        y, x = divmod(index, n)
        for step in range(1, 193):
            t = step / 192
            xx = round(x + (center - x) * t)
            yy = round(y + (center - y) * t)
            candidate = yy * n + xx
            if red(candidate):
                pixels[index] = source[candidate]
                break
        else:
            raise ValueError("No red background sample")
    for i in range(n):
        for index in (i, (n - 1) * n + i, i * n, i * n + n - 1):
            r, g, b = pixels[index]
            if r - g <= 75 or r - b <= 75:
                raise ValueError("Non-red exterior pixel")
    result = Image.new("RGB", image.size)
    result.putdata(pixels)
    return result


def main():
    source = Path(sys.argv[1])
    if hashlib.sha256(source.read_bytes()).hexdigest() != EXPECTED_SHA256:
        raise SystemExit("Source does not match the selected red MaoFan icon.")
    with Image.open(source) as image:
        original = image.convert("RGB")
    if original.size != (1254, 1254):
        raise SystemExit("Unexpected icon size.")
    original = extend_background(original)
    generator = (ROOT / "tool/generate_maofan_icons.mjs").read_text(encoding="utf-8")
    match = re.search(r"const mappings = (\{.*?\});", generator, re.S)
    if not match:
        raise SystemExit("Icon mapping missing.")
    mappings = json.loads(match.group(1))
    for path, size in mappings.items():
        target = ROOT / path
        original.resize((size, size), Image.Resampling.LANCZOS).save(target, "PNG")
        with Image.open(target) as result:
            if result.size != (size, size) or result.mode != "RGB":
                raise RuntimeError(f"Invalid icon: {path}")
    original.resize((256, 256), Image.Resampling.LANCZOS).save(
        ROOT / "windows/runner/resources/app_icon.ico", "ICO",
        sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)],
    )
    (ROOT / "assets/maofan-icon-original.jpeg").write_bytes(source.read_bytes())
    print(f"Generated {len(mappings) + 1} launcher and logo resources.")

if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python tool/generate_maofan_icons.py /path/to/original.jpeg")
    main()
