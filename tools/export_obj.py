#!/usr/bin/env python3
"""Read the shipped geometry, list named parts and export a selection as Wavefront OBJ."""
# SPDX-License-Identifier: MIT
import argparse
import fnmatch
import json
import math
import mmap
from pathlib import Path
import re
import struct
import sys

ART = Path(__file__).resolve().parents[1] / "app" / "Art"
MESH = struct.Struct("<8f")
WR3D = struct.Struct("<5f")
FACE = struct.Struct("<3I")
HEADER = struct.Struct("<4s3I6f")


def identifier(value):
    return re.sub(r"[^a-zA-Z0-9_.-]+", "_", value)


def inventory(scene):
    if scene == "garden":
        for file in sorted(ART.glob("*.wtr")):
            with file.open("rb") as f:
                magic, version, vertices, elements, *_ = HEADER.unpack(f.read(HEADER.size))
            if magic != b"WR3D" or version != 1:
                raise ValueError("Invalid WR3D header: " + file.name)
            if HEADER.size + vertices * WR3D.size + elements * 4 != file.stat().st_size:
                raise ValueError("Unexpected size: " + file.name)
            part = dict(name=file.stem, family="Garden", pivot=(0, 0, 0))
            block = dict(at=HEADER.size, vertices=vertices, elements=elements,
                         slots=[dict(paint=file.stem, offset=0, count=elements)])
            yield file, part, block, WR3D
        return
    folder = ART / {"orbit": "Orbit", "racing": "Pit"}[scene]
    index = json.loads((folder / "Pit.json").read_bytes())
    file = folder / "Pit.bin"
    if index["version"] != 2 or index["bytes"] != file.stat().st_size:
        raise ValueError("Invalid asset index")
    if len(index["groups"]) != len(index["surfaces"]):
        raise ValueError("Mismatched group count")
    for group, block in zip(index["groups"], index["surfaces"]):
        if group["name"] != block["key"]:
            raise ValueError("Mismatched group and vertex block")
        yield file, group, block, MESH


def export_part(write, part, origin, local):
    file, group, block, fmt = part
    start, nv, ne = block["at"], block["vertices"], block["elements"]
    base = start + nv * fmt.size
    end = base + 4 * ne
    if min(start, nv, ne) < 0 or ne % 3 or end > file.stat().st_size:
        raise ValueError("Malformed buffer length")
    x, y, z = (0, 0, 0) if local else group["pivot"]
    write("o " + identifier(group["name"]) + "\n")
    with file.open("rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as data:
        for at in range(start, base, fmt.size):
            values = fmt.unpack_from(data, at)
            if not all(map(math.isfinite, values)):
                raise ValueError("Invalid vertex")
            write("v %.9g %.9g %.9g\n" % (values[0] + x, values[1] + y, values[2] + z))
            write("vt %.9g %.9g\n" % values[-2:])
            if fmt is MESH:
                write("vn %.9g %.9g %.9g\n" % values[3:6])
        last = 0
        for slot in block["slots"]:
            number = slot["count"]
            if slot["offset"] != last or number < 0 or number % 3 or last + number > ne:
                raise ValueError("Invalid material range")
            write("usemtl " + identifier(slot["paint"]) + "\n")
            for at in range(base + 4*last, base + 4*(last+number), FACE.size):
                face = FACE.unpack_from(data, at)
                if max(face) >= nv:
                    raise ValueError("Face index out of bounds")
                a, b, c = (n + origin for n in face)
                if fmt is MESH:
                    write(f"f {a}/{a}/{a} {b}/{b}/{b} {c}/{c}/{c}\n")
                else:
                    write(f"f {a}/{a} {b}/{b} {c}/{c}\n")
            last += number
        if last != ne:
            raise ValueError("Incomplete material table")
    return nv


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("scene", choices=["orbit", "racing", "garden"])
    cli.add_argument("--part", default="*", help="Case-sensitive glob matching a named part")
    cli.add_argument("--family", default="*", help="Case-sensitive glob matching a family")
    cli.add_argument("--local", action="store_true", help="Omit stored pivot translations")
    cli.add_argument("-o", "--output", type=Path, help="New .obj path. List only when omitted.")
    args = cli.parse_args()
    chosen = [row for row in inventory(args.scene)
              if fnmatch.fnmatchcase(row[1]["name"], args.part)
              and fnmatch.fnmatchcase(row[1]["family"], args.family)]
    if not chosen:
        cli.error("No matching parts. Check assets and filters.")
    if not args.output:
        print("name\tfamily\tvertices\ttriangles")
        for _, g, b, _ in chosen:
            print(g["name"], g["family"], b["vertices"], b["elements"]//3, sep="\t")
        return
    if args.output.suffix.lower() != ".obj":
        cli.error("Choose a new file ending in .obj")
    license_id = "by-nc" if args.scene == "racing" else "by"
    handle = args.output.open("x", encoding="utf-8", newline="\n")
    try:
        with handle:
            handle.write("# AnywhereXR © 2026 qnianjinri-del and contributors\n")
            handle.write("# https://github.com/qnianjinri-del/AnywhereXR · See THIRD_PARTY.md\n")
            handle.write(f"# Original art: https://creativecommons.org/licenses/{license_id}/4.0/\n")
            origin = 1
            for part in chosen:
                origin += export_part(handle.write, part, origin, args.local)
    except BaseException:
        args.output.unlink(missing_ok=True)
        raise
    print("Exported", len(chosen), "groups,", origin-1, "vertices to", args.output)
    print("Original art licence: CC", license_id.upper(), "4.0 · see THIRD_PARTY.md")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, struct.error) as error:
        print("Export failed:", error, file=sys.stderr)
        sys.exit(1)
