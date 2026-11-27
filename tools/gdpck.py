"""gdpck - read and write Godot 4 PCK files (pack formats 2 and 3). Original code, GPL-3.0-or-later.

Adapted from Buckdroid Roulette's tools/gdpck.py (format 2 only there). PC-side developer tool: it reads a
standalone .pck (or one embedded at the end of an .exe), and writes a new PCK that copies original entries
(streamed, never fully loaded into memory), replaces some and adds new ones. The on-device installer implements the
same format; this file is the reference it is tested against. It never contains or ships game data.

Format 3 (Godot 4.4+; Machine Party, Godot 4.5.2), all little endian:
    header : "GDPC", u32 pack_version=3, u32 major, u32 minor, u32 patch, u32 pack_flags,
             u64 file_base, u64 dir_offset, 16 x u32 reserved        (112 bytes)
    data   : file contents, each starting on a 16-byte boundary
    dir    : at dir_offset (16-byte aligned): u32 count, then per file: u32 path_len (padded to 4),
             path bytes WITHOUT "res://" (NUL padded), u64 offset (relative to file_base), u64 size, 16 B md5,
             u32 file_flags
    pack_flags: 1 = directory encrypted (unsupported), 2 = REL_FILEBASE (file_base relative to the PCK start)
Format 2 (Godot 4.0-4.2): no dir_offset, the directory follows the header, paths keep "res://".
Paths are always handled as "res://..." by this module, whatever the format stores.
"""
from __future__ import annotations

import hashlib
import os
import struct
import sys
from dataclasses import dataclass
from typing import BinaryIO, Callable, Iterable

MAGIC = b"GDPC"
FLAG_ENCRYPTED = 1
FLAG_REL_FILEBASE = 2
ALIGN = 16  # data and directory alignment used by Godot 4.5's exporter


@dataclass
class Entry:
    path: str        # "res://..."
    offset: int      # absolute offset in the source file
    size: int
    md5: bytes
    flags: int


class Pck:
    def __init__(self, path: str):
        self.path = path
        self.f: BinaryIO = open(path, "rb")
        self.start = self._find_start()
        self.f.seek(self.start)
        magic, self.pack_version, *self.engine = struct.unpack("<4sIIII", self.f.read(20))
        if magic != MAGIC:
            raise ValueError(f"{path}: no PCK found")
        if self.pack_version not in (2, 3):
            raise ValueError(f"{path}: pack format {self.pack_version} is not supported (need 2 or 3)")
        self.pack_flags, file_base = struct.unpack("<IQ", self.f.read(12))
        if self.pack_flags & FLAG_ENCRYPTED:
            raise ValueError(f"{path}: the PCK directory is encrypted")
        if self.pack_version == 3:
            (dir_offset,) = struct.unpack("<Q", self.f.read(8))
            self.file_base = self.start + file_base
            self.f.seek(self.start + dir_offset)
        else:
            self.f.read(64)
            self.file_base = file_base if self.start == 0 or file_base > self.start else self.start + file_base
        (count,) = struct.unpack("<I", self.f.read(4))
        self.entries: list[Entry] = []
        for _ in range(count):
            (n,) = struct.unpack("<I", self.f.read(4))
            p = self.f.read(n).rstrip(b"\0").decode("utf-8")
            if not p.startswith("res://"):
                p = "res://" + p
            off, size = struct.unpack("<QQ", self.f.read(16))
            md5 = self.f.read(16)
            (fl,) = struct.unpack("<I", self.f.read(4))
            self.entries.append(Entry(p, self.file_base + off, size, md5, fl))
        self.by_path = {e.path: e for e in self.entries}

    def _find_start(self) -> int:
        self.f.seek(0)
        if self.f.read(4) == MAGIC:
            return 0
        self.f.seek(-12, os.SEEK_END)
        size, magic = struct.unpack("<Q4s", self.f.read(12))
        if magic != MAGIC:
            raise ValueError(f"{self.path}: neither a .pck nor an executable with an embedded PCK")
        return self.f.seek(0, os.SEEK_END) - 12 - size

    def read(self, path: str) -> bytes:
        e = self.by_path[path]
        self.f.seek(e.offset)
        return self.f.read(e.size)

    def copy_to(self, e: Entry, out: BinaryIO, md5) -> None:
        self.f.seek(e.offset)
        left = e.size
        while left:
            chunk = self.f.read(min(left, 1 << 20))
            out.write(chunk)
            md5.update(chunk)
            left -= len(chunk)

    def file_sha256(self) -> str:
        """SHA-256 of the whole source file (what patches/versions.json records for a standalone .pck)."""
        h = hashlib.sha256()
        self.f.seek(0)
        for chunk in iter(lambda: self.f.read(1 << 20), b""):
            h.update(chunk)
        return h.hexdigest()


def write_pck(out_path: str, engine: Iterable[int], items: list[tuple[str, int, Callable[[BinaryIO, object], None]]],
              progress: Callable[[int, int], None] | None = None) -> None:
    """items: (res path, size, writer(out, md5)). Writes a format-3 PCK like Godot 4.5's exporter does."""
    items = list(items)
    header = 112
    file_base = header
    offsets, cur = [], 0
    for _, size, _ in items:
        offsets.append(cur)
        cur += size + (-size % ALIGN)
    md5s = []
    tmp = out_path + ".part"
    with open(tmp, "wb") as out:
        out.write(b"\0" * header)
        for i, (p, size, writer) in enumerate(items):
            out.seek(file_base + offsets[i])
            h = hashlib.md5()
            writer(out, h)
            md5s.append(h.digest())
            out.write(b"\0" * (-size % ALIGN))
            if progress:
                progress(i + 1, len(items))
        dir_offset = file_base + cur
        out.seek(dir_offset)
        out.write(struct.pack("<I", len(items)))
        for (p, size, _), off, md5 in zip(items, offsets, md5s):
            b = p.removeprefix("res://").encode("utf-8")
            pad = -len(b) % 4
            out.write(struct.pack("<I", len(b) + pad) + b + b"\0" * pad)
            out.write(struct.pack("<QQ", off, size) + md5 + struct.pack("<I", 0))
        out.seek(0)
        out.write(struct.pack("<4sIIII", MAGIC, 3, *engine))
        out.write(struct.pack("<IQQ", FLAG_REL_FILEBASE, file_base, dir_offset))
        out.write(b"\0" * 64)
    os.replace(tmp, out_path)


def bytes_writer(data: bytes):
    def w(out, md5):
        out.write(data)
        md5.update(data)
    return w


def copy_writer(pck: Pck, e: Entry):
    return lambda out, md5: pck.copy_to(e, out, md5)


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser(description="List, hash or extract a Godot 4 PCK (format 2 or 3).")
    ap.add_argument("file")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--hash", action="store_true", help="SHA-256 of the whole file")
    ap.add_argument("--extract", metavar="OUTDIR", help="local analysis only; never commit the output")
    ap.add_argument("--match", default="", help="substring filter for --list/--extract")
    a = ap.parse_args()
    pck = Pck(a.file)
    print(f"format {pck.pack_version}, engine {'.'.join(map(str, pck.engine))}, {len(pck.entries)} files",
          file=sys.stderr)
    if a.hash:
        print(pck.file_sha256())
    for e in pck.entries:
        if a.match not in e.path:
            continue
        if a.list:
            print(f"{e.size}\t{e.path}")
        if a.extract:
            dst = os.path.join(a.extract, e.path.replace("res://", ""))
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as o:
                o.write(pck.read(e.path))
