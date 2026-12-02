#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
[ -d .git ] || { echo "sync.sh: run it from the tower-infra repo" >&2; exit 1; }

copy() {
  local dest=$1; shift
  mkdir -p "$dest"
  cp -p --remove-destination "$@" "$dest/"
}

redact_env() {
  if grep -vqE '^[[:space:]]*(#.*)?$|^[A-Za-z_][A-Za-z0-9_]*=[^"'"'"']*$' "$1"; then
    echo "redact_env: $1 has a line that is not KEY=value without quotes. Check it by hand." >&2
    exit 1
  fi
  grep -oE '^[A-Za-z_][A-Za-z0-9_]*=' "$1" > "$2"
}

copy proxy       /etc/caddy/Caddyfile "$HOME"/proxy/{docker-compose.yml,use-haziqhilmi.sh}
copy arcane      "$HOME"/arcane/docker-compose.yml
copy portainer   "$HOME"/portainer/docker-compose.yml
copy monitoring  "$HOME"/monitoring/{docker-compose.yml,prometheus.yml}
copy b2-backup   "$HOME"/b2-backup/{backup.sh,restore-test.sh,rotate.py,status.py,home-filter.txt,RECOVERY.md,tg.sh}
copy tower-watch "$HOME"/bin/tower-watch.sh
copy claude-box  "$HOME"/claude-box/{Dockerfile,docker-compose.yml,box.sh,browser-idle-stop.sh,browser-mcp.sh,cdp-proxy.conf,socket-proxy.cfg}
redact_env "$HOME"/proxy/cloudflare.env proxy/cloudflare.env.example
redact_env "$HOME"/arcane/.env          arcane/.env.example
redact_env "$HOME"/claude-box/.env      claude-box/.env.example

rm -rf systemd && mkdir systemd
find "$HOME"/.config/systemd/user -maxdepth 1 -type f \( -name '*.service' -o -name '*.timer' \) -exec cp -p {} systemd/ \;

crontab -l > crontab.txt

# The repo is public: replace the LAN IPs, Tailscale IPs and tailnet name in the copies (never in the live files).
grep -rlIE '192\.168\.[0-9]+\.[0-9]+|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]+\.[0-9]+|tail[a-z0-9]+\.ts\.net' \
    --exclude=sync.sh --exclude-dir=.git . | xargs -r sed -i -E \
    -e 's/192\.168\.[0-9]+\.[0-9]+/<lan-ip>/g' \
    -e 's/100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]+\.[0-9]+/<tailscale-ip>/g' \
    -e 's/tail[a-z0-9]+\.ts\.net/<tailnet>.ts.net/g'

if grep -rnIE '[0-9]{8,10}:[A-Za-z0-9_-]{35}|K005[A-Za-z0-9+/]{20,}|(TOKEN|SECRET|PASSWORD|API_KEY)[A-Z_]*=[A-Za-z0-9+/_-]{8,}' \
    --exclude='*.env.example' --exclude-dir=.git . | grep -v 'POSTGRES_PASSWORD=restoretest'; then
  echo "sync.sh: possible secret in the lines above. Do not commit." >&2
  exit 1
fi
git status --short
