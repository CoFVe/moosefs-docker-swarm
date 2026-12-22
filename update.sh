#!/usr/bin/env bash
# Safe upgrade of the MooseFS Docker stack following MooseFS's documented order:
#   backup metadata -> GUI/CLI -> metalogger -> master -> chunkservers (one by one) -> client
#
# Usage: ./update.sh [TARGET_TAG]   (default: 2.1)

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

CURRENT_TAG="$(current_version)"
TARGET_TAG="${1:-${IMAGE_TAG:-$DEFAULT_TAG}}"

check_prereqs

if [ "$CURRENT_TAG" = "$TARGET_TAG" ] && [ "${FORCE:-0}" != "1" ]; then
  log "Already running tag ${TARGET_TAG}; nothing to do (use FORCE=1 ./update.sh to recreate)."
  exit 0
fi

log "=== Updating MooseFS stack: ${CURRENT_TAG} -> ${TARGET_TAG} ==="

BACKUP="$(backup_metadata "$CURRENT_TAG" "$TARGET_TAG")"
log "Keep this backup until you verify the new version: ${BACKUP}"
pull_images "$TARGET_TAG"

log "1/5 Upgrading CGI / CLI (GUI >= master)..."
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfscgi

log "2/5 Upgrading metalogger (metalogger >= master)..."
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfsmetalogger
wait_seconds 5

log "3/5 Upgrading master (wait for chunkserver reconnection)..."
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfsmaster
wait_for_master

log "4/5 Upgrading chunkservers one by one (master >= chunkserver)..."
for cs in "${CHUNKSERVERS[@]}"; do
  log "  -> ${cs}"
  IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate "$cs"
  wait_seconds "$CS_WAIT"
done

log "5/5 Remounting client (master >= client)..."
if is_running mfsclient && [ -e /dev/fuse ]; then
  IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfsclient
elif is_running mfsclient; then
  warn "/dev/fuse unavailable; leaving mfsclient as is"
fi

save_version "$TARGET_TAG"
log "=== Update complete (${TARGET_TAG}) ==="
log "Verify chunk status in the GUI (http://localhost:9425) or with mfscli -SIC."
log "To roll back: ./rollback.sh ${CURRENT_TAG}"
