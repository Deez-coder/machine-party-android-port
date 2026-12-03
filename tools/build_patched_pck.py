"""build_patched_pck - PC reference implementation of the install pipeline. Original code, GPL-3.0-or-later.
Adapted from Buckdroid Roulette's tools/build_patched_pck.py.

    python tools/build_patched_pck.py "<Steam folder>/Machine Party.pck" .work/patched.pck [--dev] [--android]

Steps (the same ones the on-device installer performs):
  1. open the user's .pck and check it against patches/versions.json
  2. copy every original file unchanged, except the ones a step below replaces or removes
  3. add our own code from src/ under res://port/
  4. rewrite project.binary: our autoloads go first, then the settings overrides for the target
  5. register our script classes (patches/autoloads.json "script_classes") in the global class list
  6. remove the GDExtension descriptors (GodotSteam, steam-multiplayer-peer, audio_gate): our builds never load them
  7. write the new PCK. The output never leaves the developer's machine (.work/ is gitignored).

Texture transcoding (--android) comes in a later phase; desktop test builds keep the S3TC textures.
"""
from __future__ import annotations

import argparse
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(__file__))
from gdpck import Pck, bytes_writer, copy_writer, write_pck  # noqa: E402
from ecfg import ProjectBinary  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "src")
SRC_DEV = os.path.join(ROOT, "src_dev")
RES_PREFIX = "res://port/"
CLASS_CACHE = "res://.godot/global_script_class_cache.cfg"


def load_json(*parts):
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as f:
        return json.load(f)


EXTENSION_LIST = "res://.godot/extension_list.cfg"


def identify(pck: Pck, versions: dict):
    """Cheap identification by engine version and the md5 of project.binary (the full hash is --full-hash)."""
    pb = pck.by_path.get("res://project.binary")
    if pb is None:
        return None
    for v in versions["supported"]:
        if v["engine"] == ".".join(map(str, pck.engine)) and pb.md5.hex() == v["project_binary_md5"]:
            return v
    return None


def add_script_classes(text: str, classes: list[dict]) -> str:
    """Appends entries to the global class list (a Godot text resource: list=[{...}, {...}])."""
    end = text.rstrip().rfind("]")
    entries = []
    for c in classes:
        if f'"class": &"{c["class"]}"' in text:
            continue
        entries.append("{\n" + f'"base": &"{c["base"]}",\n"class": &"{c["class"]}",\n"icon": "",\n'
                       f'"is_abstract": false,\n"is_tool": false,\n"language": &"GDScript",\n'
                       f'"path": "{RES_PREFIX + c["script"]}"\n' + "}")
    if not entries:
        return text
    return text[:end].rstrip() + ", " + ", ".join(entries) + "]\n"


def swap_type(data: bytes, old: str, new: str, expected: int) -> bytes:
    """Renames a class in a binary resource (RSRC) where it is stored as a type string: u32 length (with NUL) then the
    name. Only same-length names, so no offset in the file moves. Fails unless exactly `expected` places match."""
    assert len(old) == len(new)
    key = (len(old) + 1).to_bytes(4, "little") + old.encode() + b"\0"
    if data.count(key) != expected:
        raise SystemExit(f"type swap {old}: expected {expected} matches, found {data.count(key)}")
    return data.replace(key, (len(new) + 1).to_bytes(4, "little") + new.encode() + b"\0")


def collect(folder: str, prefix: str) -> dict[str, bytes]:
    out = {}
    for base, _, files in os.walk(folder):
        for fn in files:
            if fn.endswith((".gd", ".tscn", ".tres", ".png", ".svg", ".json", ".cfg", ".gdextension")):
                full = os.path.join(base, fn)
                rel = os.path.relpath(full, folder).replace(os.sep, "/")
                with open(full, "rb") as f:
                    out[prefix + rel] = f.read()
    return out


def parse_value(val: str):
    if val in ("true", "false"):
        return val == "true"
    try:
        return int(val)
    except ValueError:
        pass
    try:
        return float(val)
    except ValueError:
        return val


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("source")
    ap.add_argument("out")
    ap.add_argument("--android", action="store_true", help="apply the Android settings overrides")
    ap.add_argument("--full-hash", action="store_true", help="also check the SHA-256 of the whole .pck")
    ap.add_argument("--dev", action="store_true", help="add the dev-only test driver (src_dev/); never for users")
    ap.add_argument("--dev-set", action="append", default=[], metavar="KEY=VALUE",
                    help="dev experiments only: set a project setting")
    ap.add_argument("--skip-version-check", action="store_true", help="development only")
    ap.add_argument("--etc2-dir", help="folder written by tools/transcode_etc2.gd: its textures replace the desktop "
                    "VRAM data in place, and every remap gets a path.etc2 line pointing at the same file")
    a = ap.parse_args()

    t0 = time.time()
    pck = Pck(a.source)
    versions = load_json("patches", "versions.json")
    autoload_cfg = load_json("patches", "autoloads.json")
    ver = identify(pck, versions)
    if ver is None and not a.skip_version_check:
        sys.exit("Unsupported game version (project.binary does not match patches/versions.json).")
    print(f"game: {ver['name'] if ver else 'UNKNOWN'}  engine {'.'.join(map(str, pck.engine))}  {len(pck.entries)} files")
    if a.full_hash and ver:
        h = pck.file_sha256()
        if h != ver["pck_sha256"]:
            sys.exit(f"PCK hash mismatch: {h}")
        print("full PCK hash ok")

    ours = collect(SRC, RES_PREFIX)
    # Multiplayer: Godot loads the WebRTC GDExtension listed here (src/net/webrtc.gdextension; its library is in the
    # APK, or next to the PC executable). Replaces the game's list (GodotSteam and others, removed above).
    ours[EXTENSION_LIST] = (RES_PREFIX + "net/webrtc.gdextension" + chr(10)).encode("utf-8")
    autoloads = [(x["name"], x["script"]) for x in autoload_cfg["autoloads"]]
    if a.dev:
        ours.update(collect(SRC_DEV, RES_PREFIX + "dev/"))
        autoloads.append(("PortTestDriver", "dev/test_driver.gd"))
        autoloads.append(("PortNetDriver", "dev/net_driver.gd"))

    pb = ProjectBinary(pck.read("res://project.binary"))
    first_game_autoload = next(k for k in pb.keys() if k.startswith("autoload/"))
    for name, rel in autoloads:
        pb.insert_before(first_game_autoload, f"autoload/{name}", "*" + RES_PREFIX + rel)
    overrides = versions["overrides"]["common"] | (versions["overrides"]["android"] if a.android else {})
    for k, v in overrides.items():
        pb.set(k, v)
    for kv in a.dev_set:
        key, _, val = kv.partition("=")
        pb.set(key, parse_value(val))
        print(f"dev setting {key} = {parse_value(val)!r}")

    replaced = {
        "res://project.binary": pb.to_bytes(),
        CLASS_CACHE: add_script_classes(pck.read(CLASS_CACHE).decode("utf-8"),
                                        autoload_cfg.get("script_classes", [])).encode("utf-8"),
    }
    for sw in versions.get("type_swaps", []):
        for path in sw["files"]:
            replaced[path] = swap_type(pck.read(path), sw["from"], sw["to"], sw["count"])
    dropped = set(versions.get("remove_files", []))
    if a.etc2_dir:
        n = 0
        for e in pck.entries:
            if not e.path.endswith(".import"):
                continue
            text = pck.read(e.path).rstrip(b"\0").decode("utf-8")
            lines = text.split("\n")
            target = next((l.split("=", 1)[1].strip('"') for l in lines if l.startswith(("path.s3tc=", "path.bptc="))),
                          None)
            if target is None:
                continue
            local = os.path.join(a.etc2_dir, target.replace("res://", ""))
            if not os.path.exists(local):
                sys.exit(f"missing converted texture for {target} (run tools/transcode_etc2.gd)")
            with open(local, "rb") as f:
                replaced[target] = f.read()
            # Phones pick the remap entry matching their texture support (etc2/astc). Some scenes name the desktop
            # file directly, so the converted data takes that file's place and path.etc2 points at the same file;
            # the .ctex header carries the real format.
            lines = [l for l in lines if not l.startswith("path.etc2=")]
            i = next(k for k, l in enumerate(lines) if l.startswith(("path.s3tc=", "path.bptc=")))
            lines.insert(i + 1, f'path.etc2="{target}"')
            replaced[e.path] = "\n".join(lines).encode("utf-8")
            n += 1
        print(f"textures: {n} converted textures written in place of the desktop data")

    items = []
    for e in pck.entries:
        if e.path in dropped or e.path in ours:
            continue
        if e.path in replaced:
            data = replaced.pop(e.path)
            items.append((e.path, len(data), bytes_writer(data)))
        else:
            items.append((e.path, e.size, copy_writer(pck, e)))
    for p, data in ours.items():
        items.append((p, len(data), bytes_writer(data)))
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    write_pck(a.out, pck.engine, items)
    print(f"wrote {a.out}: {len(items)} files ({len(ours)} ours, {len(dropped)} removed), "
          f"{os.path.getsize(a.out) / 1e6:.0f} MB in {time.time() - t0:.1f} s")


if __name__ == "__main__":
    main()
