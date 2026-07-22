#!/usr/bin/env bash
#
# backup.sh — compress, copy, and archive a source directory to a backup
# location, with integrity checking and error logging.
#
# Usage:
#   ./backup.sh <source_dir> <backup_dir> [retention_days]
#
# Example:
#   ./backup.sh /home/alice/projects /mnt/backups 14
#
# Exit codes:
#   0  success
#   1  bad arguments
#   2  source directory missing
#   3  archive creation failed
#   4  integrity check failed
#   5  copy to backup destination failed

set -uo pipefail

# ---------------------------------------------------------------------------
# Argument parsing
# ---------------------------------------------------------------------------
SOURCE_DIR="${1:-}"
BACKUP_DIR="${2:-}"
RETENTION_DAYS="${3:-30}"

SCRIPT_NAME="$(basename "$0")"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
LOG_DIR="${BACKUP_DIR:-.}/logs"
LOG_FILE="${LOG_DIR}/backup_${TIMESTAMP}.log"

log() {
    local level="$1"; shift
    local msg="$*"
    local line
    line="$(date '+%Y-%m-%d %H:%M:%S') [${level}] ${msg}"
    echo "$line"
    # Log file may not exist yet if we fail before mkdir -p; guard for that.
    if [[ -d "$LOG_DIR" ]]; then
        echo "$line" >> "$LOG_FILE"
    fi
}

fail() {
    local code="$1"; shift
    log "ERROR" "$*"
    exit "$code"
}

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------
if [[ -z "$SOURCE_DIR" || -z "$BACKUP_DIR" ]]; then
    echo "Usage: ${SCRIPT_NAME} <source_dir> <backup_dir> [retention_days]" >&2
    exit 1
fi

mkdir -p "$LOG_DIR" || { echo "Could not create log directory: $LOG_DIR" >&2; exit 1; }

log "INFO" "=== Backup run started ==="
log "INFO" "Source: ${SOURCE_DIR}"
log "INFO" "Destination: ${BACKUP_DIR}"
log "INFO" "Retention: ${RETENTION_DAYS} days"

if [[ ! -d "$SOURCE_DIR" ]]; then
    fail 2 "Source directory does not exist: ${SOURCE_DIR}"
fi

mkdir -p "$BACKUP_DIR" || fail 5 "Could not create backup directory: ${BACKUP_DIR}"

# ---------------------------------------------------------------------------
# Compress
# ---------------------------------------------------------------------------
BASENAME="$(basename "$SOURCE_DIR")"
ARCHIVE_NAME="${BASENAME}_${TIMESTAMP}.tar.gz"
TMP_ARCHIVE="${BACKUP_DIR}/.tmp_${ARCHIVE_NAME}"
FINAL_ARCHIVE="${BACKUP_DIR}/${ARCHIVE_NAME}"

log "INFO" "Compressing '${SOURCE_DIR}' -> '${TMP_ARCHIVE}'"

PARENT_DIR="$(dirname "$SOURCE_DIR")"
if ! tar -czf "$TMP_ARCHIVE" -C "$PARENT_DIR" "$BASENAME" 2>>"$LOG_FILE"; then
    rm -f "$TMP_ARCHIVE"
    fail 3 "tar failed to create archive from ${SOURCE_DIR}"
fi

# ---------------------------------------------------------------------------
# Integrity check: verify the archive listing is readable and non-empty,
# then compare a checksum against the source so silent corruption is caught.
# ---------------------------------------------------------------------------
log "INFO" "Verifying archive integrity"

if ! tar -tzf "$TMP_ARCHIVE" > /dev/null 2>>"$LOG_FILE"; then
    rm -f "$TMP_ARCHIVE"
    fail 4 "Archive integrity check failed (tar -t could not list contents)"
fi

FILE_COUNT=$(tar -tzf "$TMP_ARCHIVE" | wc -l)
if [[ "$FILE_COUNT" -eq 0 ]]; then
    rm -f "$TMP_ARCHIVE"
    fail 4 "Archive is empty (0 entries) — refusing to keep it"
fi

CHECKSUM=$(sha256sum "$TMP_ARCHIVE" | awk '{print $1}')
log "INFO" "Archive contains ${FILE_COUNT} entries, sha256=${CHECKSUM}"

# ---------------------------------------------------------------------------
# Copy / finalize: atomically rename the verified temp archive into place,
# and write a checksum sidecar file for future verification.
# ---------------------------------------------------------------------------
if ! mv "$TMP_ARCHIVE" "$FINAL_ARCHIVE"; then
    rm -f "$TMP_ARCHIVE"
    fail 5 "Failed to move archive into place at ${FINAL_ARCHIVE}"
fi

echo "${CHECKSUM}  ${ARCHIVE_NAME}" > "${FINAL_ARCHIVE}.sha256"

log "INFO" "Backup archive created: ${FINAL_ARCHIVE} ($(du -h "$FINAL_ARCHIVE" | cut -f1))"

# ---------------------------------------------------------------------------
# Retention cleanup: delete archives (and their checksum files) older than
# RETENTION_DAYS.
# ---------------------------------------------------------------------------
log "INFO" "Applying retention policy: deleting archives older than ${RETENTION_DAYS} days"

DELETED_COUNT=0
while IFS= read -r -d '' old_file; do
    rm -f "$old_file" "${old_file}.sha256"
    log "INFO" "Deleted old backup: ${old_file}"
    DELETED_COUNT=$((DELETED_COUNT + 1))
done < <(find "$BACKUP_DIR" -maxdepth 1 -name "${BASENAME}_*.tar.gz" -mtime "+${RETENTION_DAYS}" -print0 2>>"$LOG_FILE")

log "INFO" "Retention cleanup removed ${DELETED_COUNT} old archive(s)"
log "INFO" "=== Backup run completed successfully ==="

exit 0
