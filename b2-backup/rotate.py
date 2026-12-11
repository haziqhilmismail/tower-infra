"""Weekly rotation restore: download 1/4 of the bucket, compare byte for byte with the local files, delete.
Every file is downloaded once every 4 weeks. Egress ~95 GB/week stays inside B2's free 3x allowance.
Usage: rotate.py <download dir> <work dir>   Prints one summary line. Exit 1 on any mismatch."""
import filecmp, json, shutil, subprocess, sys, time, zlib
from datetime import datetime
from pathlib import Path

PARTS = 4
LOCAL = {"immich/": Path("/mnt/truenas_smb/immich"), "home/": Path("/home/haziq"), "srv/": Path("/srv"),
         "harith/": Path("/home/harith")}
# shortcut: Harith's files are still in /home/haziq until his move is done; drop the fallback then.
if not all((LOCAL["harith/"] / "harith-proj/transit" / d).is_dir() for d in ("data", "run")):
    LOCAL["harith/"] = Path("/home/haziq")
dest, work = Path(sys.argv[1]), Path(sys.argv[2])
part = int(time.time() // (7 * 86400)) % PARTS  # changes every week

# --min-age 24h: skip files the last nightly backup may not have copied yet
out = subprocess.run(["rclone", "lsjson", "-R", "--files-only", "--min-age", "24h", "--fast-list",
                      "b2:immich-home"], capture_output=True, text=True, check=True).stdout
picked = [o for o in json.loads(out) if zlib.crc32(o["Path"].encode()) % PARTS == part]
(work / "rotation.txt").write_text("".join(o["Path"] + "\n" for o in picked))

shutil.rmtree(dest, ignore_errors=True)
dl = subprocess.run(["rclone", "copy", "b2:immich-home", str(dest), "--files-from", str(work / "rotation.txt"),
                     "--transfers", "16", "--log-level", "ERROR"], capture_output=True, text=True)

same, skipped, bad = 0, 0, []
for o in picked:
    root = next(r for r in LOCAL if o["Path"].startswith(r))
    local = LOCAL[root] / o["Path"][len(root):]
    remote_mtime = datetime.fromisoformat(o["ModTime"].replace("Z", "+00:00")).timestamp()
    # deleted locally, or changed after the backup copied it: not a backup fault
    if not local.exists() or abs(local.stat().st_mtime - remote_mtime) > 1:
        skipped += 1
    elif (dest / o["Path"]).exists() and filecmp.cmp(dest / o["Path"], local, shallow=False):
        same += 1
    else:
        bad.append(o["Path"])
gb = sum(o["Size"] for o in picked) / 1e9
shutil.rmtree(dest, ignore_errors=True)
(work / "rotation-bad.txt").write_text("".join(p + "\n" for p in bad) + dl.stderr)

print(f"rotation {part + 1}/{PARTS}: downloaded {gb:.0f} GB, {same} files identical, {len(bad)} differ,"
      f" {skipped} changed or deleted since backup")
sys.exit(1 if bad or dl.returncode or same == 0 else 0)
