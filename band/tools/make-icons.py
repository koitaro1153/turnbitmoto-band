#!/usr/bin/env python3
"""Convert an external Display bitmap header into local Vela resources."""

import argparse
import json
from pathlib import Path
import re

from PIL import Image


DEFAULT_HEADER = Path(
    "~/projects/ext/turnbitmoto-android-gsi/firmware/MotoNaviDisplay/src/ManeuverIconBitmaps.h"
)
OUTPUT = Path(__file__).resolve().parents[1] / "src/common/maneuver"
DIMENSION = 96
BYTES_PER_ICON = DIMENSION * DIMENSION // 4


def read_header(header):
    source = re.sub(r"//[^\n]*|/\*.*?\*/", "", header.read_text(), flags=re.S)
    mapping = re.search(r"kGoogleManeuverToIcon\[66\][^{]*\{([^}]*)\}", source)
    bitmaps = re.search(r"kManeuverIconBitmaps\[49\]\[2304\][^{]*\{(.*?)\}\s*;", source, re.S)
    if not mapping or not bitmaps:
        raise ValueError("expected the 66-entry map and 49 packed Display icons")
    indices = [int(value) for value in re.findall(r"\d+", mapping[1])]
    icons = [
        bytes(int(value, 16) for value in re.findall(r"0x[\da-fA-F]{2}\b", block))
        for block in re.findall(r"\{([^{}]*)\}", bitmaps[1])
    ]
    if len(icons) != 49 or any(len(icon) != BYTES_PER_ICON for icon in icons):
        raise ValueError("expected 49 icons, each 96 × 96 at two bits per pixel")
    if len(indices) != 66 or any(index >= len(icons) for index in indices):
        raise ValueError("invalid maneuver-to-icon mapping")
    return indices, icons


def write_icon(target, data, size, primary, secondary):
    palette = [(0, 0, 0, 0), (*secondary, 255), (*secondary, 255), (*primary, 255)]
    image = Image.new("RGBA", (DIMENSION, DIMENSION))
    image.putdata([palette[(byte >> shift) & 3] for byte in data for shift in (6, 4, 2, 0)])
    image.resize((size, size), Image.Resampling.LANCZOS).save(target)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("header", nargs="?", type=Path, default=DEFAULT_HEADER)
    args = parser.parse_args()
    try:
        indices, icons = read_header(args.header.expanduser())
    except (OSError, ValueError) as error:
        parser.error(str(error))
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for index, data in enumerate(icons):
        write_icon(OUTPUT / f"large-{index}.png", data, 108, (120, 190, 255), (70, 110, 150))
        write_icon(OUTPUT / f"small-{index}.png", data, 42, (235, 240, 245), (140, 150, 160))
    (OUTPUT / "map.json").write_text(json.dumps(indices) + "\n", encoding="ascii")


if __name__ == "__main__":
    main()
