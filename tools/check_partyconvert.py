"""check_partyconvert - developer check: converts every desktop texture of the game with the launcher's native
converter (PC build .work/partyconvert.exe, native/build_pc_test.bat) and compares it with tools/transcode_etc2.gd's
output (Godot's own conversion, in .work/etc2). Original code, GPL-3.0-or-later; adapted from the Buckshot Roulette
port's check_bdconvert.py. Local files only, nothing leaves the machine.

    python tools/check_partyconvert.py "<Steam folder>/Machine Party.pck" .work/etc2
"""
import os
import subprocess
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from gdpck import Pck  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    src, ref_dir = Pck(sys.argv[1]), sys.argv[2]
    exe = os.path.join(ROOT, ".work", "partyconvert.exe")
    same = differ = failed = 0
    examples = []
    with tempfile.TemporaryDirectory() as tmp:
        a, b = os.path.join(tmp, "in.ctex"), os.path.join(tmp, "out.ctex")
        for e in src.entries:
            ref = os.path.join(ref_dir, e.path.replace("res://", ""))
            if not e.path.endswith((".s3tc.ctex", ".bptc.ctex")) or not os.path.exists(ref):
                continue
            with open(a, "wb") as f:
                f.write(src.read(e.path))
            if subprocess.run([exe, a, b], capture_output=True).returncode != 0:
                failed += 1
                examples.append(("failed", e.path))
                continue
            with open(b, "rb") as f, open(ref, "rb") as g:
                out, want = f.read(), g.read()
            if out == want:
                same += 1
            else:
                differ += 1
                if len(examples) < 8:
                    first = next((i for i in range(min(len(out), len(want))) if out[i] != want[i]), min(len(out), len(want)))
                    examples.append(("differs", f"{e.path} (sizes {len(out)}/{len(want)}, first difference at byte {first})"))
    print(f"identical {same}, different {differ}, failed {failed}")
    for k, p in examples:
        print(f"  {k}: {p}")


if __name__ == "__main__":
    main()
