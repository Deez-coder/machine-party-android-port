"""check_converter - runs the launcher's on-device setup (android/java/port/launcher/Converter.java) on the PC and
compares its game.pck with tools/build_patched_pck.py --android. Developer tool, original code, GPL-3.0-or-later.

Converter runs in a plain JVM with small stand-ins for the Android classes it uses (tools/converter_pc_test/). The
texture step uses the textures tools/transcode_etc2.gd converted earlier (.work/etc2) instead of libpartyconvert
(tools/check_partyconvert.py checks that one), so both outputs must hold the same files with the same bytes. Expected
difference: the order of the added project settings in project.binary (the desktop org.json keeps no key order;
Android's does). Also checks the refresh after an app update and the error for a wrong file. Everything stays in .work/.

    python tools/check_converter.py "<Steam folder>/Machine Party_Windows/Machine Party.pck"
"""
from __future__ import annotations

import glob
import hashlib
import os
import shutil
import struct
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import package_apk  # noqa: E402
from gdpck import Pck  # noqa: E402

WORK = os.path.join(ROOT, ".work", "converter_check")
JDK = glob.glob(os.path.join(package_apk.TOOLS, "jdk17", "jdk-17*"))[0]
JSON_JAR = (glob.glob(os.path.join(os.path.expanduser("~"), ".gradle", "caches", "modules-2", "files-2.1", "org.json",
                                   "json", "*", "*", "json-*.jar")) or [None])[0]


def settings(d: bytes) -> list[tuple[str, bytes]]:
    n, o, r = struct.unpack_from("<I", d, 4)[0], 8, []
    for _ in range(n):
        kl = struct.unpack_from("<I", d, o)[0]
        k = d[o + 4:o + 4 + kl].decode()
        o += 4 + kl
        vl = struct.unpack_from("<I", d, o)[0]
        r.append((k, d[o + 4:o + 4 + vl]))
        o += 4 + vl
    return r


def main() -> None:
    game = sys.argv[1]
    if JSON_JAR is None:
        sys.exit("needs org.json (json-*.jar) in the Gradle cache: build the Android template once first")
    shutil.rmtree(WORK, ignore_errors=True)
    assets = os.path.join(WORK, "assets")
    for n, d in package_apk.payload(False).items():
        p = os.path.join(WORK, n.replace("/", os.sep))
        os.makedirs(os.path.dirname(p), exist_ok=True)
        with open(p, "wb") as f:
            f.write(d)
    pck = Pck(game)
    texmap = os.path.join(WORK, "texmap.txt")
    with open(texmap, "w") as m:
        for e in pck.entries:
            if not e.path.endswith(".import"):
                continue
            t = next((l.split("=", 1)[1].strip('"') for l in pck.read(e.path).rstrip(b"\0").decode().split("\n")
                      if l.startswith(("path.s3tc=", "path.bptc="))), None)
            if t and t in pck.by_path:
                m.write(hashlib.sha256(pck.read(t)).hexdigest() + "\t"
                        + os.path.join(ROOT, ".work", "etc2", t[len("res://"):]) + "\n")
    classes = os.path.join(WORK, "classes")
    srcs = glob.glob(os.path.join(ROOT, "tools", "converter_pc_test", "**", "*.java"), recursive=True)
    srcs.append(os.path.join(ROOT, "android", "java", "port", "launcher", "Converter.java"))
    subprocess.run([os.path.join(JDK, "bin", "javac.exe"), "-encoding", "UTF-8", "-cp", JSON_JAR, "-d", classes, *srcs],
                   check=True)

    def run(*args: str) -> str:
        # -Xmx256m: the phone app's Java memory limit (the first phone run ran out of memory; a PC JVM has far more).
        r = subprocess.run([os.path.join(JDK, "bin", "java.exe"), "-Xmx256m", f"-Dtexmap={texmap}", "-cp",
                            classes + os.pathsep + JSON_JAR, "port.launcher.Main", assets, *args],
                           capture_output=True, text=True)
        line = next((l for l in r.stdout.splitlines() if l.startswith("state=")), r.stdout + r.stderr)
        print("  " + line)
        return line

    expected = os.path.join(WORK, "expected.pck")
    subprocess.run([sys.executable, os.path.join(ROOT, "tools", "build_patched_pck.py"), game, expected, "--android",
                    "--etc2-dir", os.path.join(ROOT, ".work", "etc2")], check=True, stdout=subprocess.DEVNULL)
    out, status = os.path.join(WORK, "game.pck"), os.path.join(WORK, "status.json")
    print("setup:")
    ok = run(game, out, status).startswith("state=done")
    a, b = Pck(expected), Pck(out)
    diff = [e.path for e, f in zip(a.entries, b.entries) if e.path != f.path or a.read(e.path) != b.read(f.path)]
    ok &= len(a.entries) == len(b.entries) and diff in ([], ["res://project.binary"])
    if diff:
        ok &= sorted(settings(a.read(diff[0]))) == sorted(settings(b.read(diff[0])))
    ok &= all(hashlib.md5(b.read(e.path)).digest() == e.md5 for e in b.entries)
    print(f"  {len(b.entries)} files, differing from build_patched_pck.py: {diff or 'none'} (settings order only)")
    first = os.path.join(WORK, "first.pck")       # the refresh replaces game.pck: compare against a copy
    b.f.close()
    shutil.copyfile(out, first)
    b = Pck(first)
    print("refresh after an app update:")
    with open(os.path.join(assets, "payload", "port", "core", "settings.gd"), "a") as f:
        f.write("\n# changed\n")
    ok &= run("--refresh", out, status).startswith("state=done")
    c = Pck(out)
    changed = [e.path for e in c.entries if e.path not in b.by_path or c.read(e.path) != b.read(e.path)]
    c.f.close()
    ok &= changed == ["res://port/core/settings.gd"]
    print(f"  changed: {changed}")
    print("wrong file:")
    ok &= run(expected, os.path.join(WORK, "x.pck"), status).startswith("state=error")
    print("OK" if ok else "FAILED")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
