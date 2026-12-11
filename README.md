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
| `proxy/` | `/etc/caddy/Caddyfile`, `/srv/proxy` | The Caddy systemd service reads `/etc/caddy/Caddyfile`. Docker Compose runs `tower-dns`. |
| `arcane/` | `/srv/arcane` | Docker Compose. Arcane Docker manager on `127.0.0.1:3552`. |
| `portainer/` | `/srv/portainer` | Docker Compose. Portainer on port 9000. |
| `monitoring/` | `/srv/monitoring` | Docker Compose. Prometheus (`127.0.0.1:9090`, prometheus.haziqhilmi.com), cAdvisor (`127.0.0.1:8089`) and node-exporter (`127.0.0.1:9100`). Metrics history per container and for the host, 15 days. |
| `b2-backup/` | `/srv/b2-backup` | `b2-backup.timer` runs `backup.sh` daily and `b2-restore-test.timer` runs `restore-test.sh` weekly, both as root. The `b2-progress` timer runs `status.py`. |
| `tower-watch/` | `/srv/tower-watch/tower-watch.sh` | `tower-watch.service`. It writes a heartbeat and an outage report. |
| `claude-box/` | `~/claude-box` | Docker Compose. A Claude Code container, a Chromium browser, and a Docker socket proxy. |
| `systemd/user/` | `~/.config/systemd/user` | haziq's own systemd user units and timers. Many units start code in other folders. See the note below. |
| `systemd/system/` | `/etc/systemd/system` | System units of the communal jobs (B2, b2-progress, tower-watch) and the Caddy drop-in. |

`b2-backup/RECOVERY.md` tells you how to restore the server from Backblaze B2.

## Backups are tested each week, not only taken

`backup.sh` copies the data to the Backblaze B2 bucket `immich-home` each night. `restore-test.sh` proves each Sunday that the data in the bucket can come back. A backup that is never restored proves nothing, so the restore test does real downloads and a real database restore.

```mermaid
flowchart TD
  subgraph nightly["backup.sh: each day 03:00 MYT (b2-backup.timer)"]
    direction TB
    snap["Snapshot the live MTG SQLite DB<br/>(sqlite3 .backup) into snap/"]
    up["rclone sync: Immich upload/ and backups/<br/>(TrueNAS SMB share)"]
    home["rclone sync: /home/haziq, /srv, /home/harith<br/>through home-, srv-, harith-filter.txt,<br/>files older than 1 hour"]
    copy["rclone copy: snap/"]
    snap --> up --> home --> copy
  end
  b2[("Backblaze B2 bucket immich-home<br/>old versions kept 30 days")]
  nightly -- "rclone --bwlimit 12M" --> b2
  nightly -- "exit code not 0" --> tgfail["Telegram alert (tg.sh)"]
  nightly -- "status.py" --> tile1["Homarr tile: b2-status.json"]

  subgraph weekly["restore-test.sh: each Sunday 05:00 MYT (b2-restore-test.timer)"]
    direction TB
    lock["Wait for a running backup.sh (flock)"]
    hash["1. rclone check: SHA1 of every local file<br/>against the SHA1 in B2, no download"]
    rot["2. rotate.py: download 1/4 of the bucket<br/>to TrueNAS, compare byte for byte, delete.<br/>Each file once in 4 weeks"]
    pg["3. Restore the newest Immich dump<br/>into a throwaway Postgres (--network none),<br/>count assets, then docker rm -fv"]
    mtg["4. MTG DB snapshot:<br/>pragma integrity_check, table count"]
    lock --> hash --> rot --> pg --> mtg
  end
  b2 -- "read and download" --> weekly
  mtg --> result["Result of each check"]
  result --> tile2["Homarr tile: b2-restore-status.json"]
  result --> tgweek["Telegram message, pass or fail"]
```

Some details of the two scripts:

- `backup.sh` limits the upload to 12 MiB/s. A full-speed upload fills the home uplink, and DNS then fails for the whole house.
- The hash check and `rotate.py` skip files that changed in the last 24 hours. The nightly backup has not copied those files yet.
- `rotate.py` puts each file in one of 4 parts by the CRC32 of its path, and tests a different part each week. About 95 GB of downloads each week stay inside the free B2 egress allowance.
- If a check fails, the test keeps its work files in `/var/tmp/b2-restore-test`: the check lists, `rotation-bad.txt`, the database dump, and the MTG snapshot.

## Nothing is open to the internet

The router forwards no ports. At home, devices reach the services on the LAN. Outside the home, devices reach them only through Tailscale.

```mermaid
flowchart LR
  subgraph clients["Clients"]
    lan["Devices on the home LAN"]
    remote["Devices away from home"]
  end
  remote -- "Tailscale (tower advertises<br/>a subnet route)" --> caddy
  lan --> caddy
  cf["Cloudflare DNS<br/>*.haziqhilmi.com → tower LAN IP"] -. "name lookup" .-> clients
  cf -. "DNS challenge" .-> le["Let's Encrypt<br/>one wildcard certificate"]
  le -.-> caddy

  subgraph pve["Proxmox host"]
    pvui["Proxmox web UI"]
    truenas["TrueNAS VM<br/>8 TB mirror, SMB share"]
    subgraph tower["tower: Ubuntu Docker VM"]
      caddy["Caddy (systemd)<br/>*.haziqhilmi.com"]
      media["Media: Jellyfin, Jellyseerr,<br/>Sonarr, Radarr, Prowlarr,<br/>Bazarr, qBittorrent"]
      books["Books: Bookshelf, Libreseerr"]
      photos["Photos: Immich"]
      tools["Dashboards and tools: Homarr,<br/>Arcane, myTNB, claude-box browser"]
      caddy --> media & books & photos & tools
    end
  end
  caddy -- "web UI" --> truenas
  caddy -- "web UI" --> pvui
  photos & media -- "SMB mount /mnt/truenas_smb" --> truenas
```

The public DNS record points to a private LAN address, so it leads nowhere outside the home or the tailnet. Caddy gets the wildcard certificate through a Cloudflare DNS challenge, so no device needs a custom CA.

## Set up on a new server

1. Make the `homelab` group. Make each communal folder in `/srv` with owner `root:homelab` and mode `2775`.
2. Copy each folder back to its live path.
3. Make a `.env` from each `.env.example` and fill in the values.
4. Copy `systemd/system/` to `/etc/systemd/system` with `cp -r` and run `sudo systemctl daemon-reload`.
5. Enable each system timer and service, for example `sudo systemctl enable --now b2-backup.timer`.
6. Copy `systemd/user/` to `~/.config/systemd/user`, run `systemctl --user daemon-reload`, and enable each user unit.

Each `.env.example` holds the variable names of one live `.env` file, with no values.
These secrets are not in the repo, and no `.env.example` holds their names:

| File | Variables |
|---|---|
| `~/concert-notifier/.env` | `TELEGRAM_TOKEN`, `TELEGRAM_CHAT_ID` (`b2-backup/tg.sh` reads them) |
| `~/.config/rclone/rclone.conf` | The rclone `b2:` remote. See `b2-backup/RECOVERY.md`. |

## Units that start code in other folders

The units in `systemd/user/` and `systemd/system/` record the schedule only. These units start code that this repo does not hold:

- `concert-notifier`, `concert-editor`: `~/concert-notifier`
- `docker-status`, `jellyfin-latest`, `seerr-requests`, `truenas-status`, `jobs-status`, `wake-pc`: the homarr repo (`/srv/homarr/systemd/`, system units)
- `morning-paper`, `paper-bot`: `~/morning-paper`
- `dnd-sheet`, `t3code`: `~/dnd` and the t3 runtime. Harith's `harith-t3` and `transit-runner` are his own user units in `/home/harith`, not in this repo

On a new server, restore those folders before you enable their units.
