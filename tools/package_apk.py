"""package_apk - builds the Party Port app (the launcher APK, the only file this project publishes).
Original code, GPL-3.0-or-later. Adapted from the Buckshot Roulette port's tools/package_apk.py (same author).

Takes our engine template APK (engine/build_android.bat: Godot 4.6.3 + engine/patches, incl. the launcher, patch 0016,
and libpartyconvert.so from native/build_android.bat) and adds:
  res/mipmap*/icon*.webp our app icon (android/icon, drawn by tools/make_icon.py) in place of Godot's
  assets/_cl_            the engine command line: --main-pack <app folder>/game.pck (the game converted on the phone)
  assets/payload/        what the launcher's Converter.java puts into the game: our scripts (src/ as payload/port/),
                         versions.json and autoloads.json (patches/). This project's own code only
then zip-aligns and signs it. The APK never contains game content.
Privacy: the developer's user name, profile path and git identity are blanked in every file (compilers embed source
paths into native libraries) and the build stops if any remain.

    python tools/package_apk.py <out.apk>                          test build: debug template, local test key
    python tools/package_apk.py <out.apk> --dev                    + the dev test driver (src_dev/), for phone benches
                                                                   on the real app; never published
    python tools/package_apk.py <out.apk> --release --keystore K   the published app: release template, your own key
                                                                   (the signing tool asks for its password)
"""
from __future__ import annotations

import argparse
import glob
import io
import json
import os
import struct
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PACKAGE = "io.github.deezcoder.partyport"
TEMPLATE = os.path.join(ROOT, "engine", "godot46", "bin", "android_debug.apk")
RELEASE_TEMPLATE = os.path.join(ROOT, "engine", "godot46", "bin", "android_release.apk")   # build_android.bat release
TOOLS = os.environ.get("ANDROID_TOOLS", os.path.join(os.path.dirname(ROOT), "buckdroid roulette", ".cache"))
BUILD_TOOLS = os.path.join(TOOLS, "android", "sdk", "build-tools", "36.1.0")
TEST_KEY = os.path.join(ROOT, ".cache", "android", "test.keystore")       # tools/make_test_apk.py makes it
PAYLOAD_EXT = (".gd", ".tscn", ".tres", ".png", ".svg", ".json", ".cfg", ".gdextension")   # as tools/build_patched_pck.py collect()


def cl_blob(args: list[str]) -> bytes:
    out = struct.pack("<i", len(args))
    for a in args:
        b = a.encode("utf-8")
        out += struct.pack("<i", len(b)) + b
    return out


def collect(folder: str, prefix: str) -> dict[str, bytes]:
    out = {}
    for base, _, files in os.walk(folder):
        for fn in sorted(files):
            if fn.endswith(PAYLOAD_EXT):
                full = os.path.join(base, fn)
                with open(full, "rb") as f:
                    out[prefix + os.path.relpath(full, folder).replace(os.sep, "/")] = f.read()
    return out


def payload(dev: bool) -> dict[str, bytes]:
    files = collect(os.path.join(ROOT, "src"), "assets/payload/port/")
    with open(os.path.join(ROOT, "patches", "versions.json"), "rb") as f:
        files["assets/payload/versions.json"] = f.read()
    with open(os.path.join(ROOT, "patches", "autoloads.json"), encoding="utf-8") as f:
        autoloads = json.load(f)
    if dev:
        files.update(collect(os.path.join(ROOT, "src_dev"), "assets/payload/port/dev/"))
        autoloads["autoloads"].append({"name": "PortTestDriver", "script": "dev/test_driver.gd"})
        autoloads["autoloads"].append({"name": "PortNetDriver", "script": "dev/net_driver.gd"})
    files["assets/payload/autoloads.json"] = json.dumps(autoloads, indent=2).encode("utf-8")
    return files


def private_strings() -> list[bytes]:
    """Things about the developer's machine that must never end up in a published APK: the Windows user name, the
    user-profile path and the git identity."""
    found = set()
    user = os.environ.get("USERNAME") or os.environ.get("USER") or ""
    profile = os.environ.get("USERPROFILE") or os.path.expanduser("~")
    for v in (user, profile, profile.replace("\\", "/")):
        if v and len(v) >= 3:
            found.add(v)
    for key in ("user.name", "user.email"):
        try:
            v = subprocess.run(["git", "config", key], capture_output=True, text=True, cwd=ROOT).stdout.strip()
        except OSError:
            v = ""
        if v and len(v) >= 3:
            found.add(v)
    return sorted({f.encode("utf-8") for f in found}, key=len, reverse=True)


def scrub(data: bytes, secrets: list[bytes]) -> bytes:
    """Blanks private strings with the same number of 'x' (offsets inside binaries stay the same)."""
    for sec in secrets:
        if sec in data:
            data = data.replace(sec, b"x" * len(sec))
    return data


def icons(src: zipfile.ZipFile) -> dict[str, bytes]:
    from PIL import Image
    pics = {"icon": "legacy.png", "icon_foreground": "foreground.png", "icon_monochrome": "monochrome.png",
            "icon_background": "foreground.png"}
    out = {}
    for n in src.namelist():
        base = os.path.basename(n)[:-5] if n.startswith("res/mipmap") and n.endswith(".webp") else None
        if base not in pics:
            continue
        with Image.open(io.BytesIO(src.read(n))) as old:
            size, mode = old.size, old.mode
        with Image.open(os.path.join(ROOT, "android", "icon", pics[base])) as im:
            buf = io.BytesIO()
            im.convert(mode).resize(size, Image.LANCZOS).save(buf, "WEBP", lossless=True)
        out[n] = buf.getvalue()
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--release", action="store_true", help="release template; needs --keystore with your own key")
    ap.add_argument("--dev", action="store_true", help="add the dev test driver (never for a published build)")
    ap.add_argument("--template", default=None)
    ap.add_argument("--keystore", default=None)
    a = ap.parse_args()
    if a.release and a.keystore is None:
        sys.exit("--release needs --keystore <your signing key>")
    if a.release and a.dev:
        sys.exit("--dev is for test builds only")
    a.template = a.template or (RELEASE_TEMPLATE if a.release else TEMPLATE)
    a.keystore = a.keystore or TEST_KEY
    if not os.path.exists(a.template):
        sys.exit(f"no template at {a.template}: run engine/build_android.bat" + (" release" if a.release else ""))
    if not os.path.exists(a.keystore):
        sys.exit(f"no signing key at {a.keystore} (tools/make_test_apk.py creates the local test key)")

    secrets = private_strings()
    files = payload(a.dev)
    args = ["--main-pack", f"/storage/emulated/0/Android/data/{PACKAGE}/files/game.pck"]
    with tempfile.TemporaryDirectory() as tmp:
        unsigned = os.path.join(tmp, "unsigned.apk")
        with zipfile.ZipFile(a.template) as src, zipfile.ZipFile(unsigned, "w") as dst:
            names = src.namelist()
            if not any("libwebrtc_native.android" in n for n in names):
                sys.exit("the template has no WebRTC library: copy it to android/jniLibs (see src/net/webrtc.gdextension)")
            if "lib/arm64-v8a/libpartyconvert.so" not in names:
                sys.exit("the template has no libpartyconvert.so: run native/build_android.bat, then engine/build_android.bat")
            if not any(n.startswith("classes") and b"port/launcher/LauncherActivity" in src.read(n)
                       for n in names if n.endswith(".dex")):
                sys.exit("the template has no launcher (engine patch 0016): rebuild it with engine/build_android.bat")
            for i in src.infolist():
                n = i.filename
                if n.startswith("META-INF/") and n.endswith((".SF", ".RSA", ".MF", ".EC", ".DSA")):
                    continue
                # jniLibs holds the WebRTC library for both template types; keep only this one's.
                if n.startswith("lib/") and "libwebrtc_native." in n and (".template_debug." if a.release else ".template_release.") in n:
                    continue
                if n == "assets/_cl_" or n.startswith("assets/payload/") or (n.startswith("res/mipmap") and n.endswith(".webp")):
                    continue
                dst.writestr(i, scrub(src.read(n), secrets))
            dst.writestr(zipfile.ZipInfo("assets/_cl_"), cl_blob(args))
            for n, d in icons(src).items():
                dst.writestr(zipfile.ZipInfo(n), d)
            for n, d in sorted(files.items()):
                dst.writestr(zipfile.ZipInfo(n), d, compress_type=zipfile.ZIP_DEFLATED)
        # Nothing private may remain (also checked case-insensitively for short strings such as the user name).
        with zipfile.ZipFile(unsigned) as chk:
            for n in chk.namelist():
                d = chk.read(n)
                for sec in secrets:
                    if sec in d or (len(sec) <= 32 and sec.lower() in d.lower()):
                        sys.exit(f"refusing to package: private text found in {n}")
        aligned = os.path.join(tmp, "aligned.apk")
        subprocess.run([os.path.join(BUILD_TOOLS, "zipalign.exe"), "-f", "-p", "4", unsigned, aligned], check=True)
        jdk = glob.glob(os.path.join(TOOLS, "jdk17", "jdk-17*"))[0]
        if os.path.exists(a.out):
            os.remove(a.out)
        subprocess.run([os.path.join(jdk, "bin", "java.exe"), "-jar", os.path.join(BUILD_TOOLS, "lib", "apksigner.jar"),
                        "sign", "--ks", a.keystore]
                       + (["--ks-pass", "pass:android"] if os.path.abspath(a.keystore) == os.path.abspath(TEST_KEY) else [])
                       + ["--out", a.out, aligned], check=True)
    print(f"wrote {a.out} ({os.path.getsize(a.out) / 1e6:.1f} MB), payload {len(files)} files"
          f"{' (with the dev test driver)' if a.dev else ''}, command line {args}")


if __name__ == "__main__":
    main()
