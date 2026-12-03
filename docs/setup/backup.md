# Backup and restore

Two scripts, run from anywhere, with the stack up (backup) and `.env` present. No schedule: run a
backup before demos and after field sessions.

## Back up

```bash
scripts/backup.sh /path/to/disk/butterfly-backups
```

Creates `butterfly-<UTC time>/` in the target folder:

| File | What |
|---|---|
| `butterfly.dump` | `pg_dump -Fc` of the `butterfly` database |
| `frost.dump` | the same for FROST-Server's database `frost` (T077) |
| `photos/` | mirror of the MinIO `photos` bucket (originals under `photos/`, thumbnails under `thumbs/`) |
| `manifest.json` | time, git commit (`-dirty` if uncommitted changes), newest applied migration per app, encrypted yes/no |

The newest 7 `butterfly-*` folders are kept; older ones in the same target are deleted. Nothing else in
the target is touched. A failed backup removes its partial folder.

`mc` runs from a one-off container (`cgr.dev/chainguard/minio-client`, pinned by digest, D-031).

### Encryption (optional)

Set `BACKUP_ENCRYPTION_KEY` in `.env` to a gpg recipient (key ID or email) whose public key is in your
keyring. The dump becomes `butterfly.dump.gpg` and the photos `photos.tar.gpg`; `manifest.json` stays
readable and says `"encrypted": true`. Keep the private key somewhere other than the backup disk.

## Restore

```bash
scripts/restore.sh /path/to/disk/butterfly-backups/butterfly-<time>
```

**This deletes the current data** (`docker compose down -v`) after you type `restore`. It then starts `db`
and `minio`, restores the database and the bucket, recreates Django's MinIO user
(`scripts/minio-setup.sh`, [minio.md](minio.md): `down -v` wiped it), and starts the whole stack, which writes
FROST's users (service `frost-users`, [mqtt.md](mqtt.md)). Last, it builds the trajectories again
([MobilityDB](#mobilitydb-t088-d-134) below). Before it asks you to confirm, it checks the four
`FROST_ADMIN_*` / `FROST_SIM_*` variables in `.env` and stops if one is missing or wrong. Encrypted backups are
decrypted with your gpg private key (gpg asks for the passphrase).

### MobilityDB (T088, D-134)

The target needs the same MobilityDB version (1.3.0, the image in `compose.yaml`) as the source. `restore.sh` runs
`pg_restore` as the database superuser, which the dump's `CREATE EXTENSION mobilitydb` needs.

A dump stores a trajectory as text, and MobilityDB 1.3.0 simplifies it a little more when reading it, so some restored
trips differ by a few instants. No survey data is affected: the trajectories are derived from the points, and
`restore.sh` builds them again as its last step. If it warns that not every one was rebuilt, or after restoring a dump
by hand, run:

```bash
docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml exec django python manage.py rebuild_trajectories
```

A backup made before T088 brings a database without the extension and without these tables, so `restore.sh` skips the
rebuild and says so: run `scripts/enable-mobilitydb.fish`, then `manage.py migrate`, then `rebuild_trajectories`. A
volume older than T088 that is not being restored needs the same three steps.

## Restore test

1. Note row counts:
   `docker compose --project-directory . -f infrastructure/compose.yaml -f infrastructure/compose.dev.yaml exec db psql -U postgres -d butterfly -c "select (select count(*) from django_migrations) m, (select count(*) from survey_visit) p, (select count(*) from accounts_user) u"`
2. Make sure an uploaded photo exists (it comes from the API: init, PUT, complete).
3. `scripts/backup.sh ~/backups`
4. `scripts/restore.sh ~/backups/butterfly-<time>` (this is the wipe).
5. Run the count query again: the numbers must match.
6. The photo is in the bucket again (MinIO console) and opens from the Django admin
   (`/admin/observations/photo/`: the thumbnail links to the original).
7. `http://localhost:8080/api/v1/health/` returns `{"status":"ok",...}` and you can log in to `/admin/`.

Last run (2026-10-15): plain and encrypted backup, pruning, and a full wipe-and-restore all worked.
The photo-in-admin check could not be done then (no photo model); T049 made it possible, and `restore.sh`
now ends with `scripts/minio-setup.sh`. Run the test again to see it.
