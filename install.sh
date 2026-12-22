#!/usr/bin/env bash
# Fresh installation of the MooseFS Docker stack.
# Usage: ./install.sh [IMAGE_TAG]   (default: 2.1)
#
# Startup order: master -> metalogger + cgi -> chunkservers (one by one) -> client

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

TARGET_TAG="${1:-${IMAGE_TAG:-$DEFAULT_TAG}}"

check_prereqs

if is_installed && [ "${FORCE:-0}" != "1" ]; then
  die "MooseFS containers are already running (deployed tag: $(current_version)).
Use ./update.sh ${TARGET_TAG} to upgrade, or FORCE=1 ./install.sh to recreate."
fi

log "=== Installing MooseFS stack (tag: ${TARGET_TAG}) ==="
create_data_dirs
pull_images "$TARGET_TAG"

log "1/5 Starting mfsmaster..."
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps mfsmaster
wait_for_master

log "2/5 Starting mfsmetalogger and mfscgi..."
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps mfsmetalogger
wait_seconds 5
IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps mfscgi

log "3/5 Starting chunkservers one by one..."
for cs in "${CHUNKSERVERS[@]}"; do
  IMAGE_TAG="$TARGET_TAG" compose up -d --no-deps "$cs"
  wait_seconds "$CS_WAIT"
done

log "4/5 Starting mfsclient (if FUSE is available)..."
start_client_if_available

save_version "$TARGET_TAG"
log "=== Installation complete (${TARGET_TAG}) ==="
log "GUI: http://localhost:9425  |  Status: IMAGE_TAG=${TARGET_TAG} docker compose ps"
