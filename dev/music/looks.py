"""Cuts what looks.gd drew to size, for the page of Defilade - Radio: python3 dev/music/looks.py <folder of looks.gd>"""
import sys
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parents[2] / "src-tauri/src/music/looks"
OPEN = (2540, 1170, 3200, 1800)
HIDDEN = (2280, 1700, 3200, 1800)  # With room for the name of a song.

for name in ("auto", "off", "hidden", "slip"):
    for kind in ("", "-plain"):
        picture = Image.open(Path(sys.argv[1]) / f"{name}{kind}.png")
        cut = picture.crop(HIDDEN if name in ("hidden", "slip") else OPEN)
        cut.save(HERE / f"{name}{kind}.webp", quality=82, method=6)
