#!/usr/bin/env bash
# Weekly restore test for b2:immich-home.
# Result goes to Telegram (tg.sh) and to /srv/homer/data/b2-restore-status.json for the Homarr tile.
set -uo pipefail
cd "$(dirname "$0")"
STATUS=/srv/homer/data/b2-restore-status.json
WORK=/var/tmp/b2-restore-test   # outside the backed-up folders
IMMICH=/mnt/truenas_smb/immich
PG=b2-restore-test-pg
lines=()   # one line per check, for Telegram and the tile
failed=0

status() {  # status <state>  — keeps last_ok from the previous file
  python3 - "$STATUS" "$1" "$START" "$(printf '%s\n' "${lines[@]}")" <<'PY'
import json, sys, time
from pathlib import Path
f, state, start, text = Path(sys.argv[1]), sys.argv[2], int(sys.argv[3]), sys.argv[4]
s = json.loads(f.read_text()) if f.exists() else {}
now = int(time.time())
s.update(state=state, time=now, started=start, checks=[l for l in text.splitlines() if l])
if state in ("ok", "failed"):
    s["duration_s"] = now - start
if state == "ok":
    s["last_ok"] = now
f.write_text(json.dumps(s))
PY
}
check() {  # check <ok 0|1> <text>
  if [ "$1" = 1 ]; then lines+=("✅ $2"); else lines+=("❌ $2"); failed=1; fi
}
hashcheck() {  # hashcheck <name> <src> <dst> <filter args...>
  local name=$1 src=$2 dst=$3; shift 3
  # --min-age 24h skips files changed since the last nightly backup; --one-way ignores files deleted locally
  : > "$WORK/check-$name.txt"
  rclone check "$src" "$dst" --one-way --min-age 24h --fast-list --checkers 16 --log-level ERROR \
    --combined "$WORK/check-$name.txt" "$@" 2>"$WORK/check-$name.err"
  local same bad
  same=$(grep -c '^= ' "$WORK/check-$name.txt")
  bad=$(grep -vc '^= ' "$WORK/check-$name.txt")
  check $(( bad == 0 && same > 0 )) "$name hash check: $same files match, $bad differ or missing"
}

exec 9>/run/b2-backup.lock
flock 9   # wait for a running backup to finish first
START=$(date +%s)
rm -rf "$WORK"; mkdir -p "$WORK"
status running

# 1. Every file: compare local SHA1 with the SHA1 that B2 stores (no download)
hashcheck immich "$IMMICH" b2:immich-home/immich --filter '+ /upload/**' --filter '+ /backups/**' --filter '- **'
hashcheck home /home/haziq b2:immich-home/home --filter-from home-filter.txt
hashcheck srv /srv b2:immich-home/srv --filter-from srv-filter.txt
# shortcut: Harith's files are still in /home/haziq until his move to /home/harith is done; drop the fallback then.
HARITH=
for h in /home/harith /home/haziq; do
  [ -d $h/harith-proj/transit/data ] && [ -d $h/harith-proj/transit/run ] && { HARITH=$h; break; }
done
[ -n "$HARITH" ] && hashcheck harith "$HARITH" b2:immich-home/harith --filter-from harith-filter.txt

# 2. Download 1/4 of the bucket to TrueNAS (rotates weekly), compare byte for byte, delete
rot=$(python3 rotate.py /mnt/truenas_smb/b2-restore-test "$WORK" 2>"$WORK/rotation.err"); rc=$?
check $(( rc == 0 )) "${rot:-rotation failed, see $WORK/rotation.err}"

# 3. Restore the newest Immich database dump into a throwaway Postgres
dump=$(rclone lsf b2:immich-home/immich/backups --include '*.sql.gz' | sort | tail -1)
[ -n "$dump" ] && rclone copy "b2:immich-home/immich/backups/$dump" "$WORK"   # an empty name would copy the whole folder
image=$(docker inspect immich_postgres --format '{{.Config.Image}}')
docker rm -fv "$PG" >/dev/null 2>&1
docker run -d --name "$PG" --network none -e POSTGRES_PASSWORD=restoretest -e POSTGRES_USER=postgres \
  -e POSTGRES_DB=immich "$image" >/dev/null
for _ in $(seq 120); do   # initdb runs a temporary server first, so wait for the real one
  docker logs "$PG" 2>&1 | grep -q 'init process complete' && docker exec "$PG" pg_isready -q -U postgres && break
  sleep 2
done
gunzip -c "$WORK/$dump" | docker exec -i "$PG" psql -q -U postgres -d immich >/dev/null 2>"$WORK/pg-restore.err"
errors=$(grep -c ERROR "$WORK/pg-restore.err")
restored=$(docker exec "$PG" psql -U postgres -d immich -Atc 'select count(*) from asset' 2>/dev/null || echo 0)
live=$(docker exec immich_postgres psql -U postgres -d immich -Atc 'select count(*) from asset' 2>/dev/null || echo "?")
docker rm -fv "$PG" >/dev/null
check $(( errors == 0 && restored > 0 )) "Immich DB restore ($dump): $restored assets (live: $live), $errors SQL errors"

# 4. MTG scanner database snapshot opens and passes SQLite's integrity check
rclone copy b2:immich-home/srv/b2-backup/snap/mtg-app.db "$WORK"
integrity=$(sqlite3 "$WORK/mtg-app.db" 'pragma integrity_check' 2>&1 | head -1)
tables=$(sqlite3 "$WORK/mtg-app.db" 'select count(*) from sqlite_master' 2>/dev/null || echo 0)  # a missing file opens as an empty db
check $([ "$integrity" = ok ] && [ "$tables" -gt 0 ] && echo 1 || echo 0) "MTG database: integrity $integrity, $tables tables"

size=$(rclone size b2:immich-home --fast-list --json | python3 -c 'import json,sys; print(round(json.load(sys.stdin)["bytes"]/1e9))')
mins=$(( ($(date +%s) - START) / 60 ))
if [ "$failed" = 0 ]; then head="✅ B2 restore test passed"; status ok; else head="❌ B2 restore test FAILED"; status failed; fi
./tg.sh "$head (${mins} min, bucket ${size} GB)
$(printf '%s\n' "${lines[@]}")"
[ "$failed" = 0 ] && rm -rf "$WORK"   # keep the files after a failure, to look at
echo "$(date -Is) restore test done, failed=$failed"
exit "$failed"
