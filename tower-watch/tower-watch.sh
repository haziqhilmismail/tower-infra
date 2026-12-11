#!/usr/bin/env bash
# tower-watch: heartbeat every 30s + outage report on boot. No root needed.
#   /srv/tower-watch/heartbeat.log  one line per 30s (network + load)
#   /srv/tower-watch/outages.log    one block per unexpected/any downtime
set -u
export TZ=Asia/Kuala_Lumpur
DIR=/srv/tower-watch; mkdir -p "$DIR"
HB="$DIR/heartbeat.log"; OUT="$DIR/outages.log"
GW=$(ip route | awk '/^default/{print $3; exit}')

# ping RTT like "1.2ms", or FAIL
probe() { ping -c1 -W2 "$1" 2>/dev/null | awk -F'time=' '/time=/{split($2,a," "); print a[1]"ms"; f=1} END{if(!f) print "FAIL"}'; }

boot_report() {
  local last last_ts boot_ts how
  last=$(tail -n1 "$HB" 2>/dev/null) || return
  [ -n "$last" ] || return
  last_ts=$(date -d "${last%% *}" +%s)
  boot_ts=$(date -d "$(uptime -s)" +%s)

  # Did the previous boot shut down on purpose?
  how=$(journalctl -b -1 -q --no-pager 2>/dev/null \
    | grep -m1 -E 'Power key pressed|System is (powering down|rebooting)|Reached target .*(Power-Off|Reboot|Shutdown)' \
    | cut -c1-160)

  {
    echo "=== Boot $(date -d "@$boot_ts" '+%F %T')"
    echo "Last heartbeat : ${last%% *}"
    echo "Down for       : ~$(( (boot_ts - last_ts) / 60 )) min"
    if [ -n "$how" ]; then echo "Shutdown       : CLEAN -> $how"
    else echo "Shutdown       : UNCLEAN (power loss, VM killed/reset by Proxmox host, or kernel hang)"; fi
    echo "Last 6 heartbeats (FAIL = that check failed):"
    tail -n6 "$HB" | sed 's/^/  /'
    echo "Last kernel errors of previous boot:"
    journalctl -b -1 -k -p 0..3 -q --no-pager 2>/dev/null | tail -n5 | cut -c1-200 | sed 's/^/  /'
    echo
  } >> "$OUT"

  # keep ~1 week of heartbeats
  tail -n 20000 "$HB" > "$HB.tmp" && mv "$HB.tmp" "$HB"
}

boot_report
while :; do
  dns=$(dig +short +time=2 +tries=1 cloudflare.com @1.1.1.1 >/dev/null 2>&1 && echo ok || echo FAIL)
  echo "$(date -Is) gw=$(probe "$GW") net=$(probe 1.1.1.1) dns=$dns load=$(cut -d' ' -f1 /proc/loadavg) mem_free=$(awk '/MemAvailable/{printf "%dMB",$2/1024}' /proc/meminfo)" >> "$HB"
  sync "$HB"   # flush to disk so a power cut doesn't eat the last line
  sleep 30
done
