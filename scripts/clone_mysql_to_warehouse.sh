#!/usr/bin/env bash
set -euo pipefail

# Resolve repo root (script may be called from anywhere)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# Load .env if present
if [[ -f "${ROOT_DIR}/.env" ]]; then
  set -a
  source "${ROOT_DIR}/.env"
  set +a
else
  echo "[WARN] .env not found at ${ROOT_DIR}/.env – using environment defaults if any."
fi

# Required vars (basic validation)
: "${SRC_SSH_USER:?Missing SRC_SSH_USER}"
: "${SRC_SSH_HOST:?Missing SRC_SSH_HOST}"
: "${SRC_SSH_PORT:?Missing SRC_SSH_PORT}"
: "${SRC_DB_HOST:?Missing SRC_DB_HOST}"
: "${SRC_DB_NAME:?Missing SRC_DB_NAME}"
: "${SRC_DB_USER:?Missing SRC_DB_USER}"
: "${SRC_DB_PASS:?Missing SRC_DB_PASS}"
: "${TARGET_CONTAINER:?Missing TARGET_CONTAINER}"
: "${TARGET_DB:?Missing TARGET_DB}"
: "${TARGET_ROOT_PW:?Missing TARGET_ROOT_PW}"
: "${BACKUP_DIR:?Missing BACKUP_DIR}"
: "${RETENTION_DAYS:?Missing RETENTION_DAYS}"

# Defaults
SSH_KEY_PATH="${SSH_KEY_PATH:-}"
PMA_PORT="${PMA_PORT:-8081}"
MYSQL_PORT="${MYSQL_PORT:-3306}"

# Ensure backup dir
sudo mkdir -p "${BACKUP_DIR}"
sudo chmod 700 "${BACKUP_DIR}" || true

TS="$(date +%F_%H%M%S)"
BACKUP_FILE="${BACKUP_DIR}/${SRC_DB_NAME}_${TS}.sql.gz"

echo "[INFO] Starting clone at ${TS}"
echo "[INFO] Source: ${SRC_DB_USER}@${SRC_DB_HOST} (via ${SRC_SSH_USER}@${SRC_SSH_HOST})"
echo "[INFO] Target DB: ${TARGET_DB} in container ${TARGET_CONTAINER}"
echo "[INFO] Backup: ${BACKUP_FILE}"

# Build SSH command
SSH_OPTS=(-o IdentitiesOnly=yes -o StrictHostKeyChecking=no -p "${SRC_SSH_PORT}")
if [[ -n "${SSH_KEY_PATH}" ]]; then
  SSH_CMD=(ssh "${SSH_OPTS[@]}" -i "${SSH_KEY_PATH}" "${SRC_SSH_USER}@${SRC_SSH_HOST}")
elif [[ -n "${SSHPASS:-}" ]]; then
  # Requires sshpass installed (less secure). Prefer key-based auth.
  SSH_CMD=(sshpass -p "${SSHPASS}" ssh "${SSH_OPTS[@]}" "${SRC_SSH_USER}@${SRC_SSH_HOST}")
else
  SSH_CMD=(ssh "${SSH_OPTS[@]}" "${SRC_SSH_USER}@${SRC_SSH_HOST}")
fi

# Verify docker & mysql exist
docker exec "${TARGET_CONTAINER}" mysql --version >/dev/null

# Drop & recreate target DB for a clean snapshot
docker exec -i "${TARGET_CONTAINER}"   mysql -uroot -p"${TARGET_ROOT_PW}" -e "DROP DATABASE IF EXISTS \`${TARGET_DB}\`; CREATE DATABASE \`${TARGET_DB}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;"

# Remote dump command
REMOTE_DUMP_CMD="mysqldump -h \"${SRC_DB_HOST}\" -u \"${SRC_DB_USER}\" --password=\"${SRC_DB_PASS}\"   --single-transaction --quick --skip-lock-tables   --routines --triggers --events   --default-character-set=utf8mb4 \"${SRC_DB_NAME}\"   | sed -E 's/DEFINER[ ]*=[ ]*`[^`]*`@`[^`]*`/DEFINER=CURRENT_USER/g'   | gzip -c"

# Execute: SSH → mysqldump | gzip  ==> save .gz ==> gunzip ==> mysql import
set -o pipefail
"${SSH_CMD[@]}" "${REMOTE_DUMP_CMD}" | tee "${BACKUP_FILE}" | gunzip | docker exec -i "${TARGET_CONTAINER}" mysql -uroot -p"${TARGET_ROOT_PW}" "${TARGET_DB}"

echo "[OK] Import complete."

# Retention
find "${BACKUP_DIR}" -type f -name "${SRC_DB_NAME}_*.sql.gz" -mtime +"${RETENTION_DAYS}" -print -delete || true
echo "[OK] Retention applied (older than ${RETENTION_DAYS} days removed)."
