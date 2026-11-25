<p align="center"><img src="logo.svg" width="96" alt="tower-infra logo"></p>

# tower-infra

Configuration and scripts for `tower`, the Ubuntu Docker VM on the home Proxmox server.
The live files stay at their old paths on `tower`. This repo holds copies.

## Update the copies

1. Run `./sync.sh` on `tower`.
2. Read the `git status` output that `sync.sh` prints.
3. Commit and push the changes.

`sync.sh` copies only the files that it names. It writes `.env.example` files with the variable names and no values. In the copies, it replaces LAN IPs with `<lan-ip>`, Tailscale IPs with `<tailscale-ip>`, and the tailnet name with `<tailnet>`. The live files keep the real values.
It does not copy logs, `data/` folders, `*.bak*` files, or credentials. It skips symlinked units, because `mtg-backup` belongs to the `mtg-scanner` repo.

## What runs each part

| Folder | Live path | What runs it |
|---|---|---|
| `proxy/` | `/etc/caddy/Caddyfile`, `~/proxy` | The Caddy systemd service reads `/etc/caddy/Caddyfile`. Docker Compose runs `tower-dns`. |
| `arcane/` | `~/arcane` | Docker Compose. Arcane Docker manager on `127.0.0.1:3552`. |
| `portainer/` | `~/portainer` | Docker Compose. Portainer on port 9000. |
| `b2-backup/` | `~/b2-backup` | cron runs `backup.sh` daily and `restore-test.sh` weekly. The `b2-progress` timer runs `status.py`. |
| `tower-watch/` | `~/bin/tower-watch.sh` | `tower-watch.service`. It writes a heartbeat and an outage report. |
| `claude-box/` | `~/claude-box` | Docker Compose. A Claude Code container, a Chromium browser, and a Docker socket proxy. |
| `systemd/` | `~/.config/systemd/user` | systemd user units and timers. Many units start code in other folders. See the note below. |
| `crontab.txt` | `crontab -l` | cron. |

`b2-backup/RECOVERY.md` tells you how to restore the server from Backblaze B2.

## Set up on a new server

1. Copy each folder back to its live path.
2. Make a `.env` from each `.env.example` and fill in the values.
3. Install the crontab with `crontab crontab.txt`.
4. Copy `systemd/` to `~/.config/systemd/user`.
5. Run `systemctl --user daemon-reload`.
6. Enable each timer and service, for example `systemctl --user enable --now jobs-status.timer`.

Each `.env.example` holds the variable names of one live `.env` file, with no values.
These secrets are not in the repo, and no `.env.example` holds their names:

| File | Variables |
|---|---|
| `~/concert-notifier/.env` | `TELEGRAM_TOKEN`, `TELEGRAM_CHAT_ID` (`b2-backup/tg.sh` reads them) |
| `~/.config/rclone/rclone.conf` | The rclone `b2:` remote. See `b2-backup/RECOVERY.md`. |

## Units that start code in other folders

The units in `systemd/` record the schedule only. These units start code that this repo does not hold:

- `concert-notifier`, `concert-editor`: `~/concert-notifier`
- `docker-status`, `jellyfin-latest`, `seerr-requests`, `truenas-status`: `~/homarr`
- `jobs-status`: `~/homer/jobs-status.py`
- `morning-paper`, `paper-bot`: `~/morning-paper`
- `dnd-sheet`, `harith-t3`, `t3code`, `transit-runner`: `~/dnd`, the t3 runtimes, and `~/actions-runner-transit`

On a new server, restore those folders before you enable their units.
