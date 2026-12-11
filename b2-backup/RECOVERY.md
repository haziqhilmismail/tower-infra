# Recovery runbook: tower → Backblaze B2

Written 2026-11-11. Keep one copy of this file outside the server (phone, Google Drive, a printed copy). If the server is lost, this copy is lost with it.

## 1. Before you start

You need these items. Keep them in your password manager, not only on the server.

| Item | Where |
|---|---|
| B2 keyID (starts with `005`) | Password manager. Backblaze → Application Keys shows only the keyID again, not the key. |
| B2 applicationKey (starts with `K005`) | Password manager. If it is lost, make a new key in Backblaze → Application Keys. |
| Bucket name | `immich-home` |
| Backblaze login | backblaze.com, with your account email |

If you lose the key, log in to Backblaze and make a new application key for `immich-home`. The data does not depend on the key.

## 2. What the bucket contains

| Bucket path | Restores to | Contents |
|---|---|---|
| `immich/upload/` | `/mnt/truenas_smb/immich/upload` | All original Immich photos and videos |
| `immich/backups/` | `/mnt/truenas_smb/immich/backups` | Immich database dumps (`immich-db-backup-*.sql.gz`), one each day |
| `srv/immich-app/` | `/srv/immich-app` | Immich `docker-compose.yml` and `.env` |
| `srv/b2-backup/` | `/srv/b2-backup` | Backup scripts, this runbook, `snap/mtg-app.db` (older backups also have `snap/crontab.txt`) |
| `home/mtg-scanner/backend/data/` | same path | MTG scanner data (orders, scans, QR). The live `app.db` is not here, use `snap/mtg-app.db` |
| `srv/my-tnb/` | `/srv/my-tnb` | myTNB site, meter readings, compose file |
| `srv/proxy/` | `/srv/proxy` | Caddyfile, `cloudflare.env`, root CA, compose file |
| `srv/arr-stack/` | `/srv/arr-stack` | Compose file, `.env`, configs of Sonarr, Radarr, Prowlarr, Bazarr, qBittorrent, Jellyseerr and Jellyfin (database only) |
| `harith/harith-proj/transit/` | `/home/harith/harith-proj/transit` | Your brother's transit data (`data`, `run`) |
| `srv/library/` | `/srv/library` | Book stack: compose file, configs, books |
| `home/claude-box/` | `~/claude-box` | claude-box home |
| `srv/homer/data/`, `srv/homer/jobs-status.py` | `/srv/homer` | Homer dashboard tiles |
| `home/.config/systemd/user/` | same path | User timers (concert notifier, mtg-backup, and others) |
| `home/.cloudflared/` | same path | Cloudflare tunnel credentials |
| `home/gym/`, `home/concert-notifier/`, `home/dnd/` | same paths | Small projects without git |
| `home/.claude/projects/*/memory/` | same paths | Claude memory notes |

**Not in the backup.** You must get these again from another source.

- Media in `/mnt/truenas_smb/arr_data`. The *arr apps download it again.
- Immich `thumbs` and `encoded-video`. Immich makes them again (see step 5.6).
- Jellyfin `metadata` and `subtitles`. Jellyfin downloads them again when it scans.
- Git repositories in `~/repo`. Clone them from GitHub.
- Docker images. `docker compose pull` gets them.
- `~/.config/rclone/rclone.conf`. Make it again in step 3.

## 3. Connect rclone to the bucket

Do this on the machine that receives the data.

1. Install rclone: `sudo apt install rclone`, or `curl https://rclone.org/install.sh | sudo bash`.
2. Make the remote. Put your keyID and key in the command:

   ```bash
   rclone config create b2 b2 account=<keyID> key=<applicationKey> hard_delete=false
   ```

3. Make sure that the connection works:

   ```bash
   rclone lsd b2:immich-home
   ```

   The output must show `harith`, `home`, `immich` and `srv`.

## 4. Restore one file or one folder

Use this procedure if you deleted or changed a file by mistake and the server still works.

1. Find the file:

   ```bash
   rclone lsf -R b2:immich-home/srv/my-tnb | grep <name>
   ```

2. Copy it to a temporary folder. Do not copy it over the live file first:

   ```bash
   rclone copy b2:immich-home/srv/my-tnb/<file> ~/restore-tmp/
   ```

3. Compare the file, then move it into place.

**Old versions.** B2 keeps a deleted or changed file for 30 days.

- To see old versions: `rclone ls --b2-versions b2:immich-home/home/<folder>`. Old versions have a `-vYYYY-MM-DD-HHMMSS-000` suffix.
- To get the folder as it was at a given time:

  ```bash
  rclone copy --b2-version-at "2026-11-10 00:00:00" b2:immich-home/home/<folder> ~/restore-tmp/<folder>
  ```

After 30 days, B2 deletes the old version for good.

## 5. Restore Immich (TrueNAS mirror lost, or a new server)

This procedure is the same one that the weekly restore test does. The test proves it each Sunday.

1. Mount the storage. If TrueNAS is new, make the SMB share again. Add this line to `/etc/fstab`, and put the SMB user and password in a credentials file:

   ```
   //<lan-ip>/MySMBShare  /mnt/truenas_smb  cifs  credentials=/root/.smbcredentials,uid=1000,gid=1000,dir_mode=0777,file_mode=0777,vers=3.0,cache=none,noserverino,noauto,x-systemd.automount  0  0
   ```

2. Download the photos and the database dumps. 371 GB takes about 2–4 hours. A full restore stays inside B2's free download limit (3× the stored data each month), so it costs $0.

   ```bash
   rclone copy b2:immich-home/immich /mnt/truenas_smb/immich --transfers 16 --progress
   ```

3. Get the Immich compose folder:

   ```bash
   rclone copy b2:immich-home/srv/immich-app /srv/immich-app --exclude "postgres/**"
   ```

   Make sure that `.env` has `UPLOAD_LOCATION=/mnt/truenas_smb/immich` and `DB_DATA_LOCATION=./postgres`. The `./postgres` folder must be empty or absent.

4. Use the same Immich version as the dump. The dump file name contains it, for example `immich-db-backup-20261111T020000-v3.3.3-pg14.19.sql.gz` is Immich v3.3.3. If `.env` sets `IMMICH_VERSION`, set it to that version.

5. Start the database only, then load the newest dump:

   ```bash
   cd /srv/immich-app
   docker compose pull
   docker compose create
   docker start immich_postgres
   sleep 20   # wait until the database starts
   DUMP=$(ls /mnt/truenas_smb/immich/backups/immich-db-backup-*.sql.gz | sort | tail -1)
   gunzip -c "$DUMP" | docker exec -i immich_postgres psql -q -U postgres -d immich
   ```

   The command must show no `ERROR` lines.

6. Start Immich and make the thumbnails again:

   ```bash
   docker compose up -d
   ```

   Open Immich, go to **Administration → Jobs**, and run **Generate Thumbnails** (Missing) and **Transcode Videos** (Missing). These jobs take a few hours.

7. Make sure that the restore worked:

   ```bash
   docker exec immich_postgres psql -U postgres -d immich -Atc "select count(*) from asset"
   ```

   The number must be close to the last restore test result in Telegram (about 40,000 in Nov 2026). Open some old photos in the app.

## 6. Rebuild the whole server

Do the steps in this order. Each service depends on the steps above it.

1. Install Ubuntu, Docker and rclone. Mount the TrueNAS share at `/mnt/truenas_smb`.
2. Connect rclone (step 3).
3. Make the `homelab` group and `/srv`, then download the three folders:

   ```bash
   sudo groupadd homelab && sudo usermod -aG homelab haziq
   sudo rclone copy b2:immich-home/srv /srv --transfers 16 --progress --config ~/.config/rclone/rclone.conf
   sudo chown -R haziq:homelab /srv/* && sudo chown root:homelab /srv/* && sudo chmod 2775 /srv/*
   rclone copy b2:immich-home/home /home/haziq --transfers 16 --progress
   sudo rclone copy b2:immich-home/harith /home/harith --transfers 16 --progress --config ~/.config/rclone/rclone.conf
   sudo chown -R harith:harith /home/harith
   ```

4. Restore the MTG scanner database from the clean snapshot:

   ```bash
   cp /srv/b2-backup/snap/mtg-app.db ~/mtg-scanner/backend/data/app.db
   ```

5. Start the proxy first, because all `*.haziqhilmi.com` names go through it:

   ```bash
   cd /srv/proxy && docker compose up -d
   ```

6. Restore Immich (step 5).
7. Start the other stacks. Clone the code from GitHub first where a stack needs it (for example `mtg-scanner`):

   ```bash
   for d in /srv/arr-stack /srv/library /srv/homarr /srv/homer /srv/my-tnb /srv/monitoring /srv/arcane ~/claude-box ~/mtg-scanner/backend; do (cd "$d" && docker compose up -d); done
   ```

8. Restore the scheduled jobs:

   ```bash
   # communal jobs: system units (copies in the tower-infra repo, systemd/system/, and the homarr repo, homarr/systemd/)
   sudo cp <tower-infra>/systemd/system/*.service <tower-infra>/systemd/system/*.timer /etc/systemd/system/
   sudo systemctl link /srv/homarr/systemd/*
   sudo systemctl enable --now b2-backup.timer b2-restore-test.timer b2-progress.timer tower-watch.service \
     docker-status.timer jellyfin-latest.timer jobs-status.timer seerr-requests.timer wake-pc.service
   # personal jobs: haziq's user units
   systemctl --user daemon-reload
   systemctl --user enable --now claude-browser-idle.timer concert-notifier.timer mtg-backup.timer
   systemctl --user enable --now concert-editor.service dnd-sheet.service
   loginctl enable-linger haziq
   ```

   The backup does not keep the `*.wants` links, so this step enables each unit again. Enable `t3code.service` only after you install T3 Code again.

9. Tell your brother that the transit data is in `/home/harith/harith-proj/transit`. His app has its own deploy.
10. Run one backup and one restore test by hand, and wait for the Telegram result:

    ```bash
    sudo systemctl start b2-backup.service
    sudo systemctl start b2-restore-test.service
    ```

## 7. How the backup runs

| Job | When | Where | Alert |
|---|---|---|---|
| `backup.sh` | Each day 03:00 MYT (`b2-backup.timer`, runs as root) | `/srv/b2-backup/backup.log` | Telegram if it fails |
| `restore-test.sh` | Each Sunday 05:00 MYT (`b2-restore-test.timer`, runs as root) | `/srv/b2-backup/restore-test.log` | Telegram each time |

The weekly restore test does these checks:

1. It compares the SHA1 of every local file with the SHA1 in B2.
2. It downloads 1/4 of the bucket to `/mnt/truenas_smb/b2-restore-test` and compares each file byte for byte. Then it deletes the folder. Every file is downloaded once in 4 weeks.
3. It loads the newest Immich dump into a temporary Postgres container, then deletes the container and its volume.
4. It runs an integrity check on the MTG database snapshot.

The cost is about $2.62/month for 377 GB (Nov 2026, at $6.95/TB). The restore tests stay inside the free download limit.

If a restore test fails, read `/srv/b2-backup/restore-test.log` and the files in `/var/tmp/b2-restore-test`. `rotation-bad.txt` lists each file that differs.
