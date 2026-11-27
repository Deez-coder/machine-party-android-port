"""make_test_apk - developer-only Android test build. Original code, GPL-3.0-or-later.
Adapted from Buckdroid Roulette's tools/make_test_apk.py.

Takes an official Godot export template APK, adds an assets/_cl_ file with the command line
"--main-pack <path on the phone> [-- driver args]", zip-aligns it and signs it with a local test key
(.cache/android/test.keystore, created on first use; never committed, never used for releases). The game data is
never put inside the APK: the patched PCK is pushed to the app's external files folder. Not for distribution.

    python tools/make_test_apk.py <template.apk> <out.apk> <pck path on phone> [-- driver args...]
"""
import os
import struct
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SDK = os.environ.get("ANDROID_SDK", os.path.join(os.path.expanduser("~"), "Documents", "buckdroid roulette", ".cache", r"android\sdk"))
JDK = os.environ.get("JDK_HOME", os.path.join(os.path.expanduser("~"), "Documents", "buckdroid roulette", ".cache", r"jdk17\jdk-17.0.21.1+2"))
BUILD_TOOLS = os.path.join(SDK, "build-tools", "36.1.0")
KEYSTORE = os.path.join(ROOT, ".cache", "android", "test.keystore")


def cl_blob(args):
    out = struct.pack("<i", len(args))
    for a in args:
        b = a.encode("utf-8")
        out += struct.pack("<i", len(b)) + b
    return out


def ensure_keystore():
    if os.path.exists(KEYSTORE):
        return
    os.makedirs(os.path.dirname(KEYSTORE), exist_ok=True)
    subprocess.run([os.path.join(JDK, "bin", "keytool.exe"), "-genkeypair", "-keystore", KEYSTORE, "-alias", "test",
                    "-keyalg", "RSA", "-keysize", "2048", "-validity", "10000", "-storepass", "android",
                    "-keypass", "android", "-dname", "CN=Local test build"], check=True)


def main():
    template, out, pck_path, *extra = sys.argv[1:]
    # "--embed" instead of a phone path: official templates refuse --main-pack from outside the APK (built with
    # disable_path_overrides), so for A/B tests on official templates every file of the dev PCK is stored under
    # assets/ like a normal Godot Android export. Local test builds only: such an APK contains game data and must
    # never leave the developer's machine and phone.
    embed = pck_path.startswith("--embed=")
    args = extra if embed else ["--main-pack", pck_path] + extra
    unsigned = out + ".unsigned"
    with zipfile.ZipFile(template) as src, zipfile.ZipFile(unsigned, "w") as dst:
        for i in src.infolist():
            n = i.filename
            if n.startswith("META-INF/") and n.endswith((".SF", ".RSA", ".MF", ".EC", ".DSA")):
                continue  # old signature; apksigner signs again
            dst.writestr(i, src.read(n))
        if args:
            dst.writestr(zipfile.ZipInfo("assets/_cl_"), cl_blob(args))
        if embed:
            sys.path.insert(0, os.path.dirname(__file__))
            from gdpck import Pck
            pck = Pck(pck_path.split("=", 1)[1])
            for e in pck.entries:
                zi = zipfile.ZipInfo("assets/" + e.path.removeprefix("res://"))
                zi.compress_type = zipfile.ZIP_STORED
                dst.writestr(zi, pck.read(e.path))
            print(f"embedded {len(pck.entries)} files")
    aligned = out + ".aligned"
    subprocess.run([os.path.join(BUILD_TOOLS, "zipalign.exe"), "-f", "-p", "4", unsigned, aligned], check=True)
    ensure_keystore()
    subprocess.run([os.path.join(BUILD_TOOLS, "apksigner.bat"), "sign", "--ks", KEYSTORE, "--ks-pass", "pass:android",
                    "--out", out, aligned], check=True, env=dict(os.environ, JAVA_HOME=JDK))
    os.remove(unsigned)
    os.remove(aligned)
    print("wrote", out, "args:", args)


if __name__ == "__main__":
    main()
