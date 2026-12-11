#!/usr/bin/env bash
# Daily backup to B2 bucket immich-home. Deleted/changed files stay 30 days (bucket lifecycle rule).
set -euo pipefail
exec 9>/run/b2-backup.lock  # runs as root (b2-backup.service): reads /srv, /home/haziq and /home/harith
flock -n 9 || { echo "$(date -Is) previous run still going, skipping"; exit 0; }
cd "$(dirname "$0")"
python3 status.py running  # status for the Homarr tile
trap 'python3 status.py failed' ERR
# Stop if the share is not mounted: rclone sync from an empty folder deletes the B2 copy.
[ -n "$(ls -A /mnt/truenas_smb/immich/upload 2>/dev/null | head -1)" ] || { echo "$(date -Is) /mnt/truenas_smb not mounted, stopping"; python3 status.py failed; exit 1; }
# Consistent copy of the live MTG SQLite db (rclone would copy it mid-write)
sqlite3 /home/haziq/mtg-scanner/backend/data/app.db ".backup snap/mtg-app.db"
# --bwlimit: a full-speed upload fills the home uplink and DNS times out for the whole house
opts=(--fast-list --transfers 4 --bwlimit 6M --log-level INFO --stats 2m "$@")
rclone sync /mnt/truenas_smb/immich b2:immich-home/immich --filter '+ /upload/**' --filter '+ /backups/**' --filter '- **' "${opts[@]}"
# --min-age 1h: skip files still being written (transit tars, logs); they go up next night.
# Without it rclone fails with "source file is being updated" / "corrupted on transfer".
rclone sync /home/haziq b2:immich-home/home --filter-from home-filter.txt --min-age 1h "${opts[@]}"
rclone sync /srv b2:immich-home/srv --filter-from srv-filter.txt --min-age 1h "${opts[@]}"
rclone copy snap b2:immich-home/srv/b2-backup/snap "${opts[@]}"  # fresh snapshots, younger than 1h
# shortcut: Harith's files are still in /home/haziq until his move to /home/harith is done; drop the fallback then.
HARITH=
for h in /home/harith /home/haziq; do
  [ -d $h/harith-proj/transit/data ] && [ -d $h/harith-proj/transit/run ] && { HARITH=$h; break; }
done
# Fail closed: a sync from a folder without the data would delete harith/ in B2.
[ -n "$HARITH" ] || { echo "$(date -Is) no harith-proj/transit source, stopping"; python3 status.py failed; exit 1; }
rclone sync "$HARITH" b2:immich-home/harith --filter-from harith-filter.txt --min-age 1h "${opts[@]}"
python3 status.py ok
echo "$(date -Is) backup done"
