"""ci_selftest - checks for CI that run on made-up data only (no game files exist in CI). Original code,
GPL-3.0-or-later.

  1. gdpck: writes a small invented format-3 PCK, reads it back (paths, sizes, contents, md5s), and copies it into a
     second PCK with one entry replaced and one added, as tools/build_patched_pck.py does.
  2. patches/autoloads.json and versions.json parse, and every autoload or script class points at a file in src/.
  3. Every GDScript and Java file of ours exists where android/ and src/ expect it (non-empty, UTF-8).

    python tools/ci_selftest.py
"""
from __future__ import annotations

import hashlib
import json
import os
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from gdpck import Pck, bytes_writer, copy_writer, write_pck  # noqa: E402

failures = 0


def check(ok: bool, what: str) -> None:
    global failures
    print(("ok   " if ok else "FAIL ") + what)
    if not ok:
        failures += 1


def pck_round_trip() -> None:
    files = {
        "res://project.binary": b"ECFG" + bytes(range(60)),
        "res://scenes/dummy.txt": b"made-up test data\n" * 7,
        "res://a/b/c/empty.bin": b"",
        "res://odd_size.bin": os.urandom(1000 + 3),
    }
    with tempfile.TemporaryDirectory() as d:
        first = os.path.join(d, "first.pck")
        write_pck(first, (4, 5, 2), [(p, len(b), bytes_writer(b)) for p, b in files.items()])
        p = Pck(first)
        check(p.pack_version == 3 and p.engine == [4, 5, 2], "PCK header (format 3, engine 4.5.2)")
        check(sorted(e.path for e in p.entries) == sorted(files), "PCK paths read back")
        check(all(p.read(k) == v for k, v in files.items()), "PCK contents read back")
        check(all(e.md5 == hashlib.md5(files[e.path]).digest() for e in p.entries), "PCK md5s")
        check(all((e.offset - p.file_base) % 16 == 0 for e in p.entries), "PCK entries 16-byte aligned")

        second = os.path.join(d, "second.pck")
        items = []
        for e in p.entries:
            if e.path == "res://scenes/dummy.txt":
                items.append((e.path, 9, bytes_writer(b"replaced\n")))
            else:
                items.append((e.path, e.size, copy_writer(p, e)))
        items.append(("res://port/added.gd", 12, bytes_writer(b"extends Node")))
        write_pck(second, p.engine, items)
        q = Pck(second)
        check(q.read("res://scenes/dummy.txt") == b"replaced\n", "replaced entry")
        check(q.read("res://port/added.gd") == b"extends Node", "added entry")
        check(q.read("res://odd_size.bin") == files["res://odd_size.bin"], "copied entry unchanged")
        p.f.close()
        q.f.close()


def patch_files() -> None:
    with open(os.path.join(ROOT, "patches", "autoloads.json"), encoding="utf-8") as f:
        auto = json.load(f)
    for a in auto["autoloads"] + auto.get("script_classes", []):
        path = os.path.join(ROOT, "src", a["script"])
        check(os.path.isfile(path), f"autoloads.json: {a.get('name', a.get('class'))} -> src/{a['script']}")
    with open(os.path.join(ROOT, "patches", "versions.json"), encoding="utf-8") as f:
        ver = json.load(f)
    check(bool(ver.get("supported")), "versions.json lists a supported game version")


def sources() -> None:
    n = 0
    for top in ("src", "src_dev", os.path.join("android", "java")):
        for dirpath, _, names in os.walk(os.path.join(ROOT, top)):
            for name in names:
                if name.endswith((".gd", ".java")):
                    with open(os.path.join(dirpath, name), "rb") as f:
                        data = f.read()
                    try:
                        data.decode("utf-8")
                        good = len(data) > 0
                    except UnicodeDecodeError:
                        good = False
                    if not good:
                        check(False, f"{os.path.relpath(os.path.join(dirpath, name), ROOT)} is empty or not UTF-8")
                    n += 1
    check(n > 0, f"{n} GDScript and Java files are UTF-8 and not empty")


if __name__ == "__main__":
    pck_round_trip()
    patch_files()
    sources()
    print(f"selftest: {failures} failure(s)")
    sys.exit(1 if failures else 0)
