"""Generate all MaoFan launcher assets directly from the selected source image."""
import hashlib
import json
import re
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
EXPECTED_SHA256 = "5f5d4c0ff218c40ae80055cc8f8c72b10c87f4355b1b39e98abd1c51faf22e17"

def main():
    source = Path(sys.argv[1])
    if hashlib.sha256(source.read_bytes()).hexdigest() != EXPECTED_SHA256:
        raise SystemExit("Source does not match the selected red MaoFan icon.")
    with Image.open(source) as image:
        original = image.convert("RGB")
    if original.size != (1254, 1254):
        raise SystemExit("Unexpected icon size.")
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
