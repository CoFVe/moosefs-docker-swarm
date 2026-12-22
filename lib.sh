#!/usr/bin/env bash
# Shared helpers for install.sh, update.sh and rollback.sh.
# Sourced by the scripts in this directory; not meant to be executed directly.

set -euo pipefail

CALLER="${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}"
ROOT_DIR="$(cd "$(dirname "$CALLER")" && pwd)"

COMPOSE_FILE="${COMPOSE_FILE:-${ROOT_DIR}/docker-compose.yml}"
STATE_FILE="${STATE_FILE:-${ROOT_DIR}/.moosefs-version}"
BACKUP_DIR="${BACKUP_DIR:-${ROOT_DIR}/backups}"
MASTER_META_DIR="${MASTER_META_DIR:-${ROOT_DIR}/data/master/meta}"
DEFAULT_TAG="${DEFAULT_TAG:-2.1}"

CHUNKSERVERS=(mfschunkserver1 mfschunkserver2 mfschunkserver3 mfschunkserver4)
CS_WAIT="${CS_WAIT:-12}"
MASTER_WAIT="${MASTER_WAIT:-120}"

log()  { printf '%s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

check_prereqs() {
  command -v docker >/dev/null 2>&1 || die "docker is not installed"
  docker compose version >/dev/null 2>&1 || die "docker compose v2 is required"
  [ -f "$COMPOSE_FILE" ] || die "compose file not found: $COMPOSE_FILE"
  cd "$ROOT_DIR"
}

compose() {
  IMAGE_TAG="${IMAGE_TAG:-$DEFAULT_TAG}" docker compose -f "$COMPOSE_FILE" "$@"
}

compose_ps() {
  IMAGE_TAG="${IMAGE_TAG:-$DEFAULT_TAG}" docker compose -f "$COMPOSE_FILE" ps -q "$@"
}

is_installed() {
  [ -n "$(compose_ps)" ]
}

is_running() {
  [ -n "$(compose_ps "$1")" ]
}

create_data_dirs() {
  mkdir -p "${ROOT_DIR}/data/master/meta" "${ROOT_DIR}/data/metalogger/meta"
  for i in 1 2 3 4; do
    mkdir -p "${ROOT_DIR}/data/cs${i}/hdd0" "${ROOT_DIR}/data/cs${i}/meta"
  done
  set_data_permissions
}

# Ensure both the host user (FTP / local edits) and the container's mfs user
# (UID 100 in the image, mapped to a subuid in rootless mode) can read/write
# persistent data after containers run chown -R mfs:mfs on /var/lib/mfs.
set_data_permissions() {
  local data_root="${ROOT_DIR}/data"
  [ -d "$data_root" ] || return 0
  local host_uid host_gid
  host_uid="$(id -u)"
  host_gid="$(id -g)"

  if command -v setfacl >/dev/null 2>&1; then
    find "$data_root" -type d -exec setfacl -m \
      "u:${host_uid}:rwx,u:100:rwx,g:${host_gid}:rwx" {} +
    find "$data_root" -type d -exec setfacl -m \
      "d:u:${host_uid}:rwx,d:u:100:rwx,d:g:${host_gid}:rwx" {} +
    find "$data_root" -type f -exec setfacl -m \
      "u:${host_uid}:rw,u:100:rw,g:${host_gid}:rw" {} +
  else
    warn "setfacl not available; using chmod -R a+rwX on ${data_root}"
    chmod -R a+rwX "$data_root"
  fi
}

wait_seconds() {
  local seconds="$1"
  log "Waiting ${seconds}s for chunk registration / synchronization..."
  sleep "$seconds"
}

# Master is serving clients once TCP port 9421 is open inside its container.
wait_for_master() {
  local deadline=$((SECONDS + MASTER_WAIT))
  log "Waiting for mfsmaster to become ready (up to ${MASTER_WAIT}s)..."
  until compose exec -T mfsmaster bash -c 'exec 3<>/dev/tcp/127.0.0.1/9421' 2>/dev/null; do
    if (( SECONDS >= deadline )); then
      die "mfsmaster did not become ready within ${MASTER_WAIT}s (see compose logs mfsmaster)"
    fi
    sleep 2
  done
  log "mfsmaster is ready"
}

pull_images() {
  local tag="$1"
  log "Pulling images for tag ${tag}..."
  IMAGE_TAG="$tag" compose pull
}

current_version() {
  if [ -f "$STATE_FILE" ]; then
    local v
    v="$(tr -d '[:space:]' < "$STATE_FILE")"
    [ -n "$v" ] && { printf '%s' "$v"; return 0; }
  fi
  local img
  img="$(docker inspect --format '{{.Config.Image}}' mfsmaster 2>/dev/null || true)"
  if [[ "$img" == *:* ]]; then
    printf '%s' "${img##*:}"
    return 0
  fi
  printf 'unknown'
}

save_version() {
  printf '%s\n' "$1" > "$STATE_FILE"
  log "Recorded deployed tag '$1' in ${STATE_FILE}"
}

# Copy master metadata (used before upgrade/rollback) and write a state.env marker.
# Runs the copy inside a root container so mfs-owned files are readable regardless
# of host UID mapping; skips hidden lock files.
backup_metadata() {
  local from_tag="$1" to_tag="$2" image_tag="${3:-$1}"
  local stamp dest
  stamp="$(date +%Y%m%d-%H%M%S)"
  dest="${BACKUP_DIR}/${stamp}-${from_tag}-to-${to_tag}"
  mkdir -p "$dest"
  if [ -d "$MASTER_META_DIR" ]; then
    docker run --rm --entrypoint sh \
      -v "${MASTER_META_DIR}:/source:ro" \
      -v "${dest}:/backup" \
      "${DOCKERHUB_NAMESPACE:-gerardogve}/moosefs-master:${image_tag}" -c '
        for f in /source/*; do
          [ -e "$f" ] || continue
          cp -a "$f" /backup/
        done
      '
  fi
  cat > "${dest}/state.env" <<EOF
FROM_TAG=${from_tag}
TO_TAG=${to_tag}
BACKUP_DIR=${dest}
CREATED_AT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
EOF
  printf '%s\n' "$dest" > "${BACKUP_DIR}/latest"
  log "Master metadata backup saved to ${dest}" >&2
  printf '%s' "$dest"
}

# Restore metadata from a backup using a root container, so bind-mounted files
# owned by the container's mfs user can always be replaced.
restore_metadata() {
  local from="$1" tag="$2"
  docker run --rm --entrypoint sh \
    -v "${MASTER_META_DIR}:/var/lib/mfs" \
    -v "${from}:/restore:ro" \
    "${DOCKERHUB_NAMESPACE:-gerardogve}/moosefs-master:${tag}" -c '
      set -e
      rm -f /var/lib/mfs/metadata.mfs /var/lib/mfs/metadata.mfs.back \
            /var/lib/mfs/metadata.mfs.back.* /var/lib/mfs/changelog.*.mfs
      for f in /restore/*; do
        [ "$(basename "$f")" = "state.env" ] && continue
        cp -a "$f" /var/lib/mfs/
      done
    '
}

start_client_if_available() {
  if [ -e /dev/fuse ]; then
    compose up -d --no-deps mfsclient
  else
    warn "/dev/fuse not found on this host; skipping mfsclient container"
  fi
}
