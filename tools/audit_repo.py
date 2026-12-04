"""audit_repo - fails if game content or secrets are about to enter the repository. Original code, GPL-3.0-or-later.
Adapted from Buckdroid Roulette's tools/audit_repo.py.

    python tools/audit_repo.py            # checks files staged for commit (git diff --cached)
    python tools/audit_repo.py --all      # checks every tracked file (for CI)
    python tools/audit_repo.py --apk X    # checks every entry of a built launcher APK (for CI)
    python tools/audit_repo.py --history  # checks every file version in every commit (before publishing, CI)

Checks every file for:
  - forbidden extensions (game data, Godot exports, compiled scripts, binaries, keystores)
  - Godot binary headers (PCK "GDPC", project settings "ECFG", resources "RSRC"/"RSCC", textures "GST2", GDScript
    bytecode "GDSC"), audio containers the project never ships (Ogg, WAV)
  - size over MAX_BYTES
  - folders that must stay local (.work, .cache, recovered)
  - provenance: every source file (.gd .java .py .c .cpp .h .kt) must say in its first lines that it is original code
    or one of the user's UI kits (so recovered game scripts can't slip in unnoticed)
  - patches (patches/**/*.patch, *.diff): at most PATCH_MAX_LINES changed lines and PATCH_MAX_CONTEXT context lines
Prints every problem and exits 1 if there is one. Run it in CI and before every commit.
"""
import os
import subprocess
import sys
import zipfile

MAX_BYTES = 512 * 1024
PATCH_MAX_LINES = 40
PATCH_MAX_CONTEXT = 12
FORBIDDEN_EXT = {".pck", ".exe", ".dll", ".so", ".ctex", ".scn", ".res", ".oggvorbisstr", ".mp3str", ".fontdata",
                 ".sample", ".remap", ".import", ".binary", ".gdc", ".ogg", ".ogv", ".wav", ".mp3", ".glb", ".gltf",
                 ".fbx", ".obj", ".translation", ".keystore", ".jks", ".p12", ".apk", ".aab", ".zip", ".tpz"}
FORBIDDEN_DIRS = (".work/", ".cache/", "recovered/")
MAGIC = {b"GDPC": "Godot PCK", b"ECFG": "Godot project settings", b"RSRC": "Godot binary resource",
         b"RSCC": "Godot compressed resource", b"GST2": "Godot texture", b"GDSC": "GDScript bytecode",
         b"OggS": "Ogg audio", b"RIFF": "RIFF (WAV/WebP)"}
SOURCE_EXT = {".gd", ".java", ".py", ".c", ".cpp", ".h", ".kt"}
PROVENANCE = ("original code", "taken from smo android port", "gpl-3.0")
PROVENANCE_LINES = 12


def files(all_tracked: bool):
    cmd = ["git", "ls-files"] if all_tracked else ["git", "diff", "--cached", "--name-only", "--diff-filter=ACMR"]
    out = subprocess.run(cmd, capture_output=True, text=True, check=True).stdout
    return [l for l in out.splitlines() if l]


def check_patch(text: str):
    changed = sum(1 for l in text.splitlines() if l[:1] in "+-" and not l.startswith(("+++", "---")))
    context = sum(1 for l in text.splitlines() if l.startswith(" "))
    problems = []
    if changed > PATCH_MAX_LINES:
        problems.append(f"patch changes {changed} lines (max {PATCH_MAX_LINES})")
    if context > PATCH_MAX_CONTEXT:
        problems.append(f"patch carries {context} context lines (max {PATCH_MAX_CONTEXT})")
    return problems


def check_bytes(name: str, data: bytes):
    problems = []
    norm = name.replace("\\", "/")
    ext = os.path.splitext(norm)[1].lower()
    if norm.startswith(FORBIDDEN_DIRS):
        problems.append("lives in a local-only folder")
    if ext in FORBIDDEN_EXT:
        problems.append("forbidden file type")
    if len(data) > MAX_BYTES:
        problems.append(f"too large ({len(data) // 1024} KB)")
    if data[:4] in MAGIC and not (norm.startswith("res/") and data[:4] == b"RIFF" and data[8:12] == b"WEBP"):
        problems.append(f"looks like {MAGIC[data[:4]]}")   # (an APK's own res/ icons are WebP, also RIFF)
    if ext in SOURCE_EXT:
        head = "\n".join(data.decode("utf-8", "replace").splitlines()[:PROVENANCE_LINES]).lower()
        if not any(p in head for p in PROVENANCE):
            problems.append("no 'Original code' / UI-kit provenance note in its first lines")
    if norm.startswith("patches/") and ext in (".patch", ".diff"):
        problems += check_patch(data.decode("utf-8", "replace"))
    return problems


def main():
    bad = 0
    if "--apk" in sys.argv:
        apk = sys.argv[sys.argv.index("--apk") + 1]
        with zipfile.ZipFile(apk) as z:
            names = z.namelist()
            for n in names:
                # The launcher APK legitimately holds our engine library and our own payload; everything else is
                # checked like a repository file. Game data must never be inside.
                if n.startswith("lib/") and n.endswith(".so"):
                    continue
                data = z.read(n)
                for problem in check_bytes(n, data):
                    if problem.startswith(("forbidden file type", "too large")) and not n.startswith("assets/payload/"):
                        continue  # Android's own resources (classes.dex, resources.arsc) are large or binary
                    print(f"FAIL {apk}!{n}: {problem}")
                    bad += 1
        print(f"audit: {len(names)} APK entries checked, {bad} problem(s)")
        sys.exit(1 if bad else 0)
    if "--history" in sys.argv:
        # Every file version in every commit of every branch (each distinct blob once): what a push would publish.
        revs = subprocess.run(["git", "rev-list", "--all"], capture_output=True, text=True, check=True).stdout.split()
        seen = set()
        for rev in revs:
            tree = subprocess.run(["git", "ls-tree", "-r", rev], capture_output=True, text=True, check=True).stdout
            for line in tree.splitlines():
                meta, path = line.split("\t", 1)
                sha = meta.split()[2]
                if (sha, path) in seen:
                    continue
                seen.add((sha, path))
                data = subprocess.run(["git", "cat-file", "blob", sha], capture_output=True, check=True).stdout
                for problem in check_bytes(path, data):
                    print(f"FAIL {path} ({sha[:8]}, in {rev[:8]}): {problem}")
                    bad += 1
        print(f"audit: {len(revs)} commits, {len(seen)} file versions checked, {bad} problem(s)")
        sys.exit(1 if bad else 0)
    checked = files("--all" in sys.argv)
    for p in checked:
        if not os.path.isfile(p):
            continue
        with open(p, "rb") as f:
            data = f.read()
        for problem in check_bytes(p, data):
            print(f"FAIL {p}: {problem}")
            bad += 1
    print(f"audit: {len(checked)} files checked, {bad} problem(s)")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
