# Automated File Backup & Data Integrity Utility

## 1. What this does

A Bash utility that safely backs up a directory:

1. **Compresses** the source directory into a timestamped `.tar.gz` archive.
2. **Verifies integrity** — checks the archive lists correctly, isn't empty,
   and records a SHA-256 checksum sidecar file for later verification.
3. **Copies/finalizes** the archive into the backup destination atomically
   (built in a temp file, then `mv`'d into place, so a crashed run never
   leaves a half-written archive that looks valid).
4. **Applies a retention policy**, deleting archives older than N days.
5. **Logs everything** — timestamped INFO/ERROR lines to both stdout and a
   per-run log file, with distinct exit codes per failure mode so cron or
   monitoring can distinguish failure types.

```
03-backup-utility/
├── backup.sh                   # the backup script
├── backup.cron                 # sample crontab entry for daily runs
├── README.md
└── logs/
    └── sample_backup_run.log   # real output from a test run (see below)
```

## 2. How this maps to the resume bullet

Resume bullet: *"Developed an automated file backup and data integrity
utility using Linux, Bash, and Cron, reducing risk of data loss."*

- **Linux** → uses standard POSIX/GNU utilities (`tar`, `sha256sum`, `find`,
  `du`) with no external dependencies.
- **Bash** → `backup.sh` is a defensive Bash script (`set -uo pipefail`,
  distinct exit codes, atomic file operations, structured logging).
- **Cron** → `backup.cron` schedules it to run daily; see setup steps below.

## 3. How to run / test locally

### Run it directly

```bash
chmod +x backup.sh
./backup.sh <source_dir> <backup_dir> [retention_days]

# Example:
./backup.sh ~/projects /tmp/backups 30
```

This was tested against both a success case and a failure case:

```bash
# Success case
mkdir -p /tmp/sample_source/subdir
echo "hello world" > /tmp/sample_source/file1.txt
echo "some data" > /tmp/sample_source/subdir/file2.txt
./backup.sh /tmp/sample_source /tmp/backup_dest 30
# -> exit code 0, archive + .sha256 file created under /tmp/backup_dest

# Failure case: missing source directory
./backup.sh /tmp/does_not_exist /tmp/backup_dest
# -> exit code 2, "Source directory does not exist" logged as ERROR
```

`logs/sample_backup_run.log` in this folder is the **actual, unedited log
output** from those two runs, showing both a successful backup and a
logged error.

Verify an archive's integrity later with:

```bash
sha256sum -c sample_source_20260722_040608.tar.gz.sha256
```

### Exit codes

| Code | Meaning                                   |
|------|--------------------------------------------|
| 0    | Success                                    |
| 1    | Bad/missing arguments                      |
| 2    | Source directory doesn't exist             |
| 3    | Archive creation (`tar`) failed            |
| 4    | Integrity check failed (unreadable/empty)  |
| 5    | Copy/move to backup destination failed     |

### Set up the daily Cron job

1. Copy the script to a stable location, e.g.:
   ```bash
   sudo mkdir -p /opt/backup-utility
   sudo cp backup.sh /opt/backup-utility/
   sudo chmod +x /opt/backup-utility/backup.sh
   sudo mkdir -p /var/log/backup-utility
   ```
2. Edit `backup.cron` to point at your real source/destination paths.
3. Install it:
   ```bash
   crontab backup.cron
   # or: crontab -e   and paste the single schedule line in
   ```
4. Confirm it's installed:
   ```bash
   crontab -l
   ```
5. The job will run daily at 02:15. Check `<backup_dir>/logs/` for the
   script's own per-run logs, and `/var/log/backup-utility/cron.log` for
   raw cron stdout/stderr.
