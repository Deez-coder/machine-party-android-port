"""pc_bench - run the dev test driver's benchmark on stock Godot release templates. Original code, GPL-3.0-or-later.
Developer tool only; uses a dev PCK built from the developer's own game files, never shipped.

    python tools/pc_bench.py .work/dev.pck --engines 4.5.2 4.6.3 4.7.2 --scenes KnifeAtTheOffice:4 DiscoDodge:2 --runs 3

Expects .work/pc/<version>/mp.exe (the release template of that version; for 4.5.2 the game's own .exe, which is the
official 4.5.2 template). The PCK is hard-linked next to each template as mp.pck before every run, so a rebuilt PCK is
always the one tested. Results are appended to .work/pc/bench.csv; each run's engine log goes to .work/pc/logs/.
Runs alternate engines (A B C A B C ...) so slow drift (heat, background load) spreads evenly.
"""
from __future__ import annotations

import argparse
import os
import subprocess
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PC = os.path.join(ROOT, ".work", "pc")


def link(pck: str, dst: str) -> None:
    if os.path.exists(dst):
        os.remove(dst)
    os.link(pck, dst)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("pck")
    ap.add_argument("--engines", nargs="+", default=["4.5.2", "4.6.3", "4.7.2"])
    ap.add_argument("--scenes", nargs="+", default=["DiscoDodge:2"], help="Minigame:players")
    ap.add_argument("--runs", type=int, default=1)
    ap.add_argument("--warmup", type=float, default=10)
    ap.add_argument("--seconds", type=float, default=30)
    ap.add_argument("--out", default=os.path.join(PC, "bench.csv"))
    ap.add_argument("--extra", nargs="*", default=[], help="extra test-driver flags, e.g. --extra cleanup dump-rig")
    a = ap.parse_args()
    pck = os.path.abspath(a.pck)
    a.out = os.path.abspath(a.out)  # the game runs in the template's folder; a relative path would land there
    os.makedirs(os.path.join(PC, "logs"), exist_ok=True)
    for scene in a.scenes:
        name, _, players = scene.partition(":")
        for run in range(a.runs):
            for eng in a.engines:
                folder = os.path.join(PC, eng)
                link(pck, os.path.join(folder, "mp.pck"))
                log = os.path.join(PC, "logs", f"{name}_{players}p_{eng}_run{run + 1}.log")
                cmd = [os.path.join(folder, "mp.exe"), "--log-file", log, "--",
                       f"--bench={name}", f"--players={players or 2}", f"--warmup={a.warmup}",
                       f"--seconds={a.seconds}", f"--out={a.out}"] + [f"--{x}" for x in a.extra]
                t = time.time()
                try:
                    r = subprocess.run(cmd, cwd=folder, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                                       timeout=a.warmup + a.seconds + 240)
                    code = r.returncode
                except subprocess.TimeoutExpired:
                    code = "timeout"
                print(f"{name} {players}p {eng} run {run + 1}: exit {code}, {time.time() - t:.0f} s")
    print(open(a.out, encoding="utf-8").read())


if __name__ == "__main__":
    main()
