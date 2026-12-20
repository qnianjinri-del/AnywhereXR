#!/usr/bin/env python3
"""Install the exact release data for this checkout using only Python and curl."""
# SPDX-License-Identifier: MIT
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
ART = ROOT / "app" / "Art"
CACHE = ROOT / ".asset-cache"
ORIGIN = "https://github.com/qnianjinri-del/AnywhereXR/releases/download/"
CHUNK = 1024 * 1024


class Problem(Exception):
    pass


def safe_name(name):
    # All shipped names are portable across case-insensitive macOS volumes.
    if not re.fullmatch(r"[A-Za-z0-9._/-]+", name):
        raise Problem("Unsupported file name: " + name)
    if any(p in ("", ".", "..") or p.startswith(".") for p in name.split("/")):
        raise Problem("Unsafe file name: " + name)
    return PurePosixPath(name)


def location(root, name):
    target = root
    for part in safe_name(name).parts:
        target = target / part
        if target.is_symlink():
            raise Problem("Refusing to follow a symlink: " + str(target))
    return target


def hash_file(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for buf in iter(lambda: f.read(CHUNK), b""):
            h.update(buf)
    return h.hexdigest()


def matches(path, spec):
    return (path.is_file() and path.stat().st_size == spec["bytes"]
            and hash_file(path) == spec["sha256"])


def checked_spec():
    doc = json.loads((ROOT / "assets.json").read_bytes())
    if (doc["schema"] != 1 or not re.fullmatch(r"\d+\.\d+\.\d+", doc["version"])
            or doc["release"] != ORIGIN + "v" + doc["version"] + "/"):
        raise Problem("Unexpected asset index or origin")
    paths = set()
    for pack in doc["packs"]:
        if len(safe_name(pack["file"]).parts) != 1 or not pack["file"].endswith(".zip"):
            raise Problem("Unexpected pack name")
        for spec in [pack] + list(pack["entries"].values()):
            if (not 0 < spec["bytes"] < 2**31
                    or not re.fullmatch(r"[a-f0-9]{64}", spec["sha256"])):
                raise Problem("Invalid size or SHA-256 in assets.json")
        for name in pack["entries"]:
            safe_name(name)
            if (name.casefold() in paths or name.casefold() == "orbit/strata.msl"
                    or name.lower().endswith((".command", ".swift", ".sh", ".py", ".msl"))):
                raise Problem("Duplicate or invalid asset: " + name)
            paths.add(name.casefold())
    return doc


def fetch(pack, release, local):
    name = pack["file"]
    if local is not None:
        path = location(local, name)
        if not matches(path, pack):
            raise Problem("Missing or corrupt local archive: " + str(path))
        return path
    path = location(CACHE, name)
    if matches(path, pack):
        return path
    partial = location(CACHE, name + ".part")
    if partial.exists() and partial.stat().st_size >= pack["bytes"]:
        if matches(partial, pack):
            os.replace(partial, path)
            return path
        partial.unlink()
    cmd = ["curl", "--fail", "--show-error", "--location", "--proto", "=https",
           "--proto-redir", "=https", "--retry", "3", "--connect-timeout", "30",
           "--speed-limit", "1024", "--speed-time", "90",
           "--output", str(partial), release + name]
    print("Downloading", name, flush=True)
    resume = partial.exists() and partial.stat().st_size > 0
    result = subprocess.run(cmd[:1] + (["--continue-at", "-"] if resume else []) + cmd[1:])
    if resume and result.returncode in (33, 36):
        result = subprocess.run(cmd)
    result.check_returncode()
    if not matches(partial, pack):
        partial.unlink(missing_ok=True)
        raise Problem("Download failed SHA-256: " + name + ". Please retry.")
    os.replace(partial, path)
    return path


def stage(pack, path, folder, needed):
    with zipfile.ZipFile(path) as source:
        items = source.infolist()
        if len(items) != len(pack["entries"]) or set(source.namelist()) != set(pack["entries"]):
            raise Problem("Unexpected members in " + path.name)
        for item in items:
            name = item.filename
            record = pack["entries"][name]
            if (stat.S_ISLNK(item.external_attr >> 16) or item.is_dir()
                    or item.file_size != record["bytes"] or item.flag_bits & 1):
                raise Problem("Invalid archive entry: " + name)
            if name not in needed:
                continue
            target = location(folder, name)
            target.parent.mkdir(parents=True, exist_ok=True)
            h = hashlib.sha256()
            with source.open(item) as stream, target.open("xb") as out:
                for block in iter(lambda: stream.read(CHUNK), b""):
                    h.update(block)
                    out.write(block)
            if h.hexdigest() != record["sha256"]:
                raise Problem("Image or mesh failed SHA-256: " + name)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--from", dest="local", type=Path, metavar="DIR",
                     help="Use previously downloaded ZIPs, never access the network")
    cli.add_argument("--verify", action="store_true", help="Read-only check, never download")
    cli.add_argument("--keep", action="store_true", help="Keep downloaded ZIPs next to the checkout")
    cli.add_argument("--replace", action="store_true",
                     help="Allow replacing files that differ from the release index")
    args = cli.parse_args()
    doc = checked_spec()
    print("AnywhereXR", doc["version"], "· Original racing artwork is CC BY-NC 4.0.")
    if (ROOT / "app").is_symlink() or ART.is_symlink() or CACHE.is_symlink():
        raise Problem("Use a regular checkout without linked asset folders")
    if not location(ART, "Orbit/Strata.msl").is_file():
        raise Problem("Missing shader source. Restore app/Art/Orbit/Strata.msl from Git.")
    count, changes, work = 0, [], []
    for pack in doc["packs"]:
        needed = {}
        for name, record in pack["entries"].items():
            target = location(ART, name)
            count += 1
            if matches(target, record):
                continue
            if target.exists():
                if not target.is_file():
                    raise Problem("Expected a regular file: " + str(target))
                changes.append(name)
            needed[name] = record
        print(pack["file"], "·", len(pack["entries"]) - len(needed),
              "/", len(pack["entries"]), "verified", flush=True)
        if needed:
            work.append((pack, needed))
    if args.verify and work:
        for _, needed in work:
            print("Missing or changed:", ", ".join(list(needed)[:6]))
        raise Problem("Asset check failed. Run python3 tools/assets.py to restore missing files.")
    if changes and not args.replace:
        raise Problem("Local changes protected: " + ", ".join(changes[:6]) +
                      ". Back up your work, then use --replace to restore the release.")
    if work:
        CACHE.mkdir(exist_ok=True)
    for pack, needed in work:
        path = fetch(pack, doc["release"], args.local)
        required = sum(i["bytes"] for i in needed.values())
        if shutil.disk_usage(CACHE).free < required + 16 * CHUNK:
            raise Problem("Please free more disk space next to this checkout.")
        with tempfile.TemporaryDirectory(prefix="stage-", dir=CACHE) as scratch:
            stage(pack, path, Path(scratch), needed)
            for name in needed:
                target = location(ART, name)
                target.parent.mkdir(parents=True, exist_ok=True)
                if not args.replace and target.exists():
                    raise Problem("A local file appeared during setup: " + name)
                os.replace(location(Path(scratch), name), target)
        if not args.keep and args.local is None:
            path.unlink()
    print("Ready ·", count, "data files + Strata.msl · open app/Anywhere.xcodeproj")


if __name__ == "__main__":
    try:
        main()
    except (Problem, OSError, subprocess.CalledProcessError, zipfile.BadZipFile,
            ValueError, KeyError, TypeError, RuntimeError) as error:
        print("AnywhereXR:", error, file=sys.stderr)
        sys.exit(1)
