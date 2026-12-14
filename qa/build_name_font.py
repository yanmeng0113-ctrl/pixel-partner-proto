#!/usr/bin/env python3
"""Build the game font from the pinned Noto collection and Unihan character list."""

import argparse
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

from fontTools import subset
from fontTools.ttLib import TTFont


FONT_SHA256 = "78ef49f12c619aab713811b7527a52c3e95d8be32ecd71b76250c3ab3a700389"
UNIHAN_SHA256 = "f7a48b2b545acfaa77b2d607ae28747404ce02baefee16396c5d2d7a8ef34b5e"
FAMILY = "Pixel Partner Sans SC"
POSTSCRIPT = "PixelPartnerSansSC-Regular"
LICENSE = Path(__file__).resolve().parents[1] / "game" / "NotoSansSC-OFL.txt"


def read_member(archive, digest, member):
    data = archive.read_bytes()
    if sha256(data).hexdigest() != digest:
        raise ValueError(f"Checksum mismatch: {archive}")
    with ZipFile(BytesIO(data)) as package:
        return package.read(member)


def standard_hanzi(archive):
    mappings = read_member(archive, UNIHAN_SHA256, "Unihan_OtherMappings.txt")
    hanzi = set()
    for line in mappings.decode("utf-8").splitlines():
        if "\tkTGH\t2013:" in line:
            hanzi.add(int(line.split("\t", 1)[0][2:], 16))
    if len(hanzi) != 8105:
        raise ValueError(f"Expected 8105 standard Han characters, got {len(hanzi)}")
    return hanzi


def rename_subset(font):
    # Keep the upstream copyright and OFL, including in the exported game font.
    replacements = {
        1: FAMILY,
        3: POSTSCRIPT,
        4: FAMILY,
        6: POSTSCRIPT,
        13: LICENSE.read_text(encoding="utf-8"),
        16: FAMILY,
    }
    names = font["name"]
    for record in names.names[:]:
        if record.nameID in replacements:
            names.setName(replacements[record.nameID], record.nameID, record.platformID, record.platEncID, record.langID)
    cff = font["CFF "].cff
    top = cff.topDictIndex[0]
    top.FamilyName = top.FullName = FAMILY
    cff.fontNames[0] = POSTSCRIPT


def build(source, unihan, existing, output):
    collection = read_member(source, FONT_SHA256, "NotoSansCJK-Regular.ttc")
    with TTFont(existing) as old:
        codepoints = set(old.getBestCmap()) | standard_hanzi(unihan)
    # Face 2 is the Simplified Chinese proportional face of this collection.
    with TTFont(BytesIO(collection), fontNumber=2, recalcTimestamp=False) as font:
        if codepoints - font.getBestCmap().keys():
            raise ValueError("Noto source is missing requested UI or name glyphs")
        options = subset.Options(name_IDs=["*"], recalc_timestamp=False)
        cutter = subset.Subsetter(options=options)
        cutter.populate(unicodes=codepoints)
        cutter.subset(font)
        rename_subset(font)
        font.flavor = "woff2"
        font.save(output)
    print(f"{len(codepoints)} codepoints, {output.stat().st_size} bytes")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="source-assets.zip from the repo release")
    parser.add_argument("unihan", type=Path, help="Unihan.zip from Unicode 17.0.0")
    parser.add_argument("existing", type=Path, help="previous game font to preserve its UI coverage")
    parser.add_argument("output", type=Path, help="output WOFF2 font")
    args = parser.parse_args()
    build(args.source, args.unihan, args.existing, args.output)


if __name__ == "__main__":
    main()
