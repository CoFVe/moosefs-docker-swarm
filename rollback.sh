#!/usr/bin/env bash
# Roll back the MooseFS Docker stack to a previous image tag.
# Reverse of the upgrade order: client -> chunkservers -> master (+ metadata restore)
#   -> metalogger -> CGI/CLI
#
# Usage: ./rollback.sh [PREVIOUS_TAG]
#   If PREVIOUS_TAG is omitted, the FROM_TAG of the most recent backup made by
#   update.sh (whose TO_TAG matches the currently deployed tag) is used.

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

CURRENT_TAG="$(current_version)"

PRIOR_BACKUP=""
if [ -d "$BACKUP_DIR" ]; then
  while IFS= read -r candidate; do
    [ -f "${candidate}/state.env" ] || continue
    prior_to="$(grep '^TO_TAG=' "${candidate}/state.env" | cut -d= -f2 || true)"
    if [ "$prior_to" = "$CURRENT_TAG" ]; then
      PRIOR_BACKUP="$candidate"
      break
    fi
  done < <(ls -1dt "${BACKUP_DIR}"/*/ 2>/dev/null)
fi

TARGET_TAG="${1:-${RESTORE_TAG:-}}"
if [ -z "$TARGET_TAG" ] && [ -n "$PRIOR_BACKUP" ]; then
  TARGET_TAG="$(grep '^FROM_TAG=' "${PRIOR_BACKUP}/state.env" | cut -d= -f2 || true)"
fi
[ -n "$TARGET_TAG" ] || die "Usage: ./rollback.sh <previous-tag>  (no matching update backup found)"

check_prereqs

if [ "$CURRENT_TAG" = "$TARGET_TAG" ] && [ "${FORCE:-0}" != "1" ]; then
  log "Already running tag ${TARGET_TAG}; nothing to do."
  exit 0
fi

CLIENT_WAS_RUNNING="$(is_running mfsclient && echo 1 || echo 0)"

log "=== Rolling back MooseFS stack: ${CURRENT_TAG} -> ${TARGET_TAG} ==="
# Safety net: snapshot current metadata before making any destructive change.
SAFETY_BACKUP="$(backup_metadata "$CURRENT_TAG" "$TARGET_TAG")"
pull_images "$TARGET_TAG"

log "1/6 Stopping mfsclient (master >= client)..."
compose stop mfsclient >/dev/null 2>&1 || true

log "2/6 Stopping chunkservers (master >= chunkserver)..."
compose stop "${CHUNKSERVERS[@]}" >/dev/null 2>&1 || true

log "3/6 Stopping master and preparing metadata..."
compose stop mfsmaster >/dev/null 2>&1 || true

RESTORE_FROM="${RESTORE_FROM:-$PRIOR_BACKUP}"
if [ -n "$RESTORE_FROM" ]; then
  log "Restoring master metadata from ${RESTORE_FROM}"
  restore_metadata "$RESTORE_FROM" "$TARGET_TAG"
else
  warn "No pre-update metadata backup found for ${CURRENT_TAG}."
  warn "Rolling back without restoring metadata only works if the old master can read the current metadata."
  if [ "${CONFIRM:-0}" != "1" ]; then
    read -r -p "Continue without metadata restore? [y/N] " answer
    [[ "$answer" == [yY] ]] || die "Rollback aborted (safety backup: ${SAFETY_BACKUP})"
  fi
fi

log "4/6 Starting master (${TARGET_TAG})..."
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfsmaster
wait_for_master

log "5/6 Starting chunkservers one by one (${TARGET_TAG})..."
for cs in "${CHUNKSERVERS[@]}"; do
  IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate "$cs"
  wait_seconds "$CS_WAIT"
done

log "6/6 Starting metalogger and CGI (${TARGET_TAG})..."
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfsmetalogger
wait_seconds 5
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfscgi

if [ "$CLIENT_WAS_RUNNING" = "1" ] && [ -e /dev/fuse ]; then
  IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps --force-recreate mfsclient
fi

save_version "$TARGET_TAG"
log "=== Rollback complete (${TARGET_TAG}) ==="
log "Safety backup of pre-rollback state: ${SAFETY_BACKUP}"
