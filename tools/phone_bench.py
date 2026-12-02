"""phone_bench - run the test driver's benchmark on a phone over adb. Original code, GPL-3.0-or-later.
Developer tool only. Uses debuggable test APKs built by tools/make_test_apk.py (official templates: package
com.godot.game; our engine's templates: io.github.deezcoder.partyport, read from each APK); never touches the phone beyond installing, starting and stopping that app, writing its args file
and reading its results and log. No taps or key presses are sent.

    python tools/phone_bench.py --apk 4.5.2=.work/apk/test_4.5.2.apk --apk 4.6.3=.work/apk/test_4.6.3.apk
        --scenes ManufactureGun:2 KnifeAtTheOffice:4 --warmup 10 --seconds 30

Per scene the engines run in A B B A order (heat drift cancels out). Before every run it waits until the battery
temperature is back within 1 C of the first run's (max --cool seconds), as the Buckshot port's measurements did.
Results are appended to .work/phone/bench.csv; each run's logcat goes to .work/phone/logs/.
"""
from __future__ import annotations

import argparse
import os
import re
import subprocess
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADB = os.environ.get("ADB", os.path.join(os.path.expanduser("~"), "Documents", "buckdroid roulette", ".cache", r"android\platform-tools\adb.exe"))
PKG = "com.godot.game"   # set per APK by use_package()
KGSL = "/sys/class/kgsl/kgsl-3d0/"
EXT = f"/storage/emulated/0/Android/data/{PKG}/files"
AAPT = os.environ.get("AAPT", os.path.join(os.path.expanduser("~"), "Documents", "buckdroid roulette", ".cache", r"android\sdk\build-tools\36.1.0\aapt.exe"))


def use_package(apk: str) -> None:
    """Reads the APK's package (our templates are io.github.deezcoder.partyport since the launcher, engine patch 0016)."""
    global PKG, EXT
    out = subprocess.run([AAPT, "dump", "badging", apk], capture_output=True, text=True, errors="replace").stdout
    m = re.search(r"package: name='([^']+)'", out)
    if not m:
        raise SystemExit(f"cannot read the package of {apk} (aapt: {AAPT})")
    PKG = m.group(1)
    EXT = f"/storage/emulated/0/Android/data/{PKG}/files"
OUT = os.path.join(ROOT, ".work", "phone")


def adb(*args, check=True, timeout=600) -> str:
    r = subprocess.run([ADB, *args], capture_output=True, text=True, encoding="utf-8", errors="replace",
                       timeout=timeout)
    if check and r.returncode != 0:
        raise RuntimeError(f"adb {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def battery_temp() -> float:
    m = re.search(r"temperature: (\d+)", adb("shell", "dumpsys", "battery"))
    return int(m.group(1)) / 10 if m else 0.0


def run_as(cmd: str) -> str:
    return adb("shell", "run-as", PKG, "sh", "-c", f"'{cmd}'", check=False)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apk", action="append", required=True, help="engine=path")
    ap.add_argument("--scenes", nargs="+", required=True, help="Minigame:players")
    ap.add_argument("--warmup", type=float, default=10)
    ap.add_argument("--seconds", type=float, default=30)
    ap.add_argument("--cool", type=float, default=240, help="max seconds to wait for the phone to cool")
    ap.add_argument("--extra", default="", help="extra driver flags, e.g. '--shots=5 --shot-dir=user:/'")
    ap.add_argument("--no-install", action="store_true", help="the APK is already installed")
    ap.add_argument("--base-temp", type=float, help="cool to this battery temperature before each run")
    ap.add_argument("--variant", action="append", default=[],
                    help="NAME=key:value,key:value - graphics.ini for one run variant (one APK, variants alternate)")
    a = ap.parse_args()
    apks = dict(x.split("=", 1) for x in a.apk)
    engines = list(apks)
    # Variants: same APK, different graphics.ini (PortSettings reads <external files>/config/graphics.ini).
    variants = {}
    for v in a.variant:
        vname, _, pairs = v.partition("=")
        variants[vname] = "".join(f"{k} = {val}\n" for k, _, val in (p.partition(":") for p in pairs.split(",") if p))
    if variants:
        apk = apks[engines[0]]
        apks = {v: apk for v in variants}
        engines = list(variants)
    os.makedirs(os.path.join(OUT, "logs"), exist_ok=True)
    os.makedirs(os.path.join(OUT, "shots"), exist_ok=True)
    csv_path = os.path.join(OUT, "bench.csv")
    installed = engines[0] if a.no_install else None
    base_temp = a.base_temp
    for scene in a.scenes:
        name, _, players = scene.partition(":")
        order = engines + engines[::-1] if len(engines) == 2 else engines
        for n, eng in enumerate(order):
            use_package(apks[eng])
            if installed is None or (installed != eng and apks[installed] != apks[eng]):
                print(f"installing {eng} ...", flush=True)
                adb("install", "-r", apks[eng], timeout=900)
            installed = eng
            if variants:
                # As the app user: a file the shell user creates there is not readable by the app.
                run_as(f"mkdir -p {EXT}/config && printf \"{variants[eng]}\" > {EXT}/config/graphics.ini")
            adb("shell", "am", "force-stop", PKG)
            t = battery_temp()
            if base_temp is None:
                base_temp = t
            waited = 0
            while t > base_temp + 1.0 and waited < a.cool:
                time.sleep(15)
                waited += 15
                t = battery_temp()
            run_as(f"echo --bench={name} --players={players or 2} --warmup={a.warmup} --seconds={a.seconds}"
                   f" {a.extra} > files/bench_args.txt; rm -f files/bench.csv")
            adb("logcat", "-c")
            # The launcher activity differs between template versions (4.6: GodotAppLauncher, 4.5: GodotApp).
            activity = adb("shell", "cmd", "package", "resolve-activity", "--brief", "-c",
                           "android.intent.category.LAUNCHER", PKG).strip().splitlines()[-1]
            if "port.launcher" in activity:   # our app: start the game directly, not the launcher
                activity = f"{PKG}/com.godot.game.GodotAppLauncher"
            adb("shell", "am", "start", "-n", activity)
            t0 = time.time()
            status = "timeout"
            samples = []  # (MHz, busy %) every ~0.5 s while the driver measures; apps can't read these counters
            measuring = False
            while time.time() - t0 < a.warmup + a.seconds + 200:
                if measuring:
                    out = adb("shell", f"cat {KGSL}devfreq/cur_freq {KGSL}gpu_busy_percentage", check=False).split()
                    if len(out) >= 2:
                        samples.append((int(out[0]) / 1e6, float(out[1].rstrip("%"))))
                    time.sleep(0.4)
                else:
                    time.sleep(2)
                log = adb("logcat", "-d", "-s", "godot:V", check=False)
                if "[bench] result" in log:
                    status = "ok"
                    break
                measuring = measuring or "[bench] measuring" in log
                # One failed adb call once ended a healthy run as "died"; require three misses in a row.
                if adb("shell", "pidof", PKG, check=False).strip():
                    misses = 0
                else:
                    misses = locals().get("misses", 0) + 1
                    if misses >= 3:
                        status = "died"
                        break
            time.sleep(2)
            log = adb("logcat", "-d", check=False)
            with open(os.path.join(OUT, "logs", f"{name}_{players}p_{eng}_{n + 1}.log"), "w", encoding="utf-8") as f:
                f.write(log)
            row = run_as("cat files/bench.csv").strip().splitlines()
            for shot in run_as("ls files").split():
                if shot.endswith(".png"):
                    with open(os.path.join(OUT, "shots", f"{eng}_{shot}"), "wb") as f:
                        f.write(subprocess.run([ADB, "exec-out", "run-as", PKG, "cat", f"files/{shot}"],
                                               capture_output=True).stdout)
                    run_as(f"rm files/{shot}")
            adb("shell", "am", "force-stop", PKG)
            mhz = sum(s[0] for s in samples) / len(samples) if samples else 0
            busy = sum(s[1] for s in samples) / len(samples) if samples else 0
            load = sum(s[0] * s[1] / 100 for s in samples) / len(samples) if samples else 0
            if row:
                new = not os.path.exists(csv_path)
                with open(csv_path, "a", encoding="utf-8") as f:
                    if new:
                        f.write(row[0] + ",run,battery_c_start,host_gpu_mhz,host_gpu_busy,host_gpu_load,host_samples\n")
                    f.write(row[-1] + f",{eng},{t:.1f},{mhz:.0f},{busy:.1f},{load:.0f},{len(samples)}\n")
            print(f"{name} {players}p {eng} #{n + 1}: {status}, battery {t:.1f} C (waited {waited} s), "
                  f"GPU {mhz:.0f} MHz x {busy:.0f}% = {load:.0f} ({len(samples)} samples), "
                  f"{row[-1] if row else 'no result'}", flush=True)


if __name__ == "__main__":
    main()
