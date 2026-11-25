"""Write the backup status JSON that the Homarr "B2 backup" tile shows.
Usage:
  status.py running | failed | ok        backup.sh calls these (ok also records the bucket size)
  status.py progress                     b2-progress.timer, every 2 min: copy rclone's last progress line
"""
import json, re, subprocess, sys, time
from pathlib import Path

FILE = Path.home() / "homer/data/b2-status.json"  # Homer serves it at :8081/assets/b2-status.json
LOG = Path(__file__).parent / "backup.log"
# rclone --stats line: "Transferred:   10.022 GiB / 91.133 GiB, 11%, 18.250 MiB/s, ETA 1h15m50s"
PROGRESS = re.compile(r"Transferred:\s+([\d.]+ \w+) / ([\d.]+ \w+), (\d+)%, ([\d.]+ \w+/s), ETA (\S+)")


def last_progress():
    with LOG.open("rb") as f:
        f.seek(max(0, LOG.stat().st_size - 200_000))  # only the log tail; the log grows for months
        tail = f.read().decode(errors="replace")
    hits = PROGRESS.findall(tail)
    if hits:
        done, total, pct, speed, eta = hits[-1]
        return {"done": done, "total": total, "pct": int(pct), "speed": speed, "eta": eta}


def main(mode):
    s = json.loads(FILE.read_text()) if FILE.exists() else {}
    now = int(time.time())
    if mode == "progress":
        if s.get("state") != "running":
            return
        s["progress"] = last_progress()
    elif mode in ("running", "failed", "ok"):
        s.update(state=mode, time=now, progress=None)
        if mode == "ok":
            s["last_ok"] = now
            out = subprocess.run(["rclone", "size", "b2:immich-home", "--fast-list", "--json"],
                                 capture_output=True, text=True)
            if out.returncode == 0:
                size = json.loads(out.stdout)
                s.update(bytes=size["bytes"], files=size["count"])
    else:
        sys.exit(f"unknown mode: {mode}")
    tmp = FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(s))
    tmp.replace(FILE)  # atomic, so the tile never reads half a file


if __name__ == "__main__":
    main(sys.argv[1])
