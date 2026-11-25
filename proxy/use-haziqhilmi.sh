#!/bin/sh
# One-time switch of tower's Caddy to *.haziqhilmi.com. Run: sudo sh ~/proxy/use-haziqhilmi.sh
set -e
cd /home/haziq/proxy
grep -q '^CF_API_TOKEN=.' cloudflare.env || { echo "Put CF_API_TOKEN=<token> in ~/proxy/cloudflare.env first"; exit 1; }

# Caddy from apt has no Cloudflare DNS module. add-package swaps in a build that has it;
# the hold stops apt upgrades from putting the plain build back.
caddy list-modules | grep -q '^dns.providers.cloudflare$' || caddy add-package github.com/caddy-dns/cloudflare
apt-mark hold caddy

mkdir -p /etc/systemd/system/caddy.service.d
printf '[Service]\nEnvironmentFile=/home/haziq/proxy/cloudflare.env\n' > /etc/systemd/system/caddy.service.d/cloudflare.conf
systemctl daemon-reload

set -a; . ./cloudflare.env; set +a
caddy validate --adapter caddyfile --config Caddyfile
cp /etc/caddy/Caddyfile /etc/caddy/Caddyfile.bak-2026-10-15
cp Caddyfile /etc/caddy/Caddyfile
systemctl restart caddy
echo "Done. Caddy is on *.haziqhilmi.com."
