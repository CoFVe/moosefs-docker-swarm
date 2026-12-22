#!/usr/bin/env bash
# Roll back the Swarm services to the currently-known 4.58.3 digests.
# Reverse of a normal upgrade: chunkservers -> master -> metaloggers -> CGI.
# This script does NOT restore metadata archives automatically.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$ROOT_DIR/.env" ] && set -a && source "$ROOT_DIR/.env" && set +a
MANAGER="${SWARM_MANAGER_HOST:?Set SWARM_MANAGER_HOST in .env or the environment}"
case "${1:-}" in
  --dry-run) DRY_RUN=1 ;;
  --execute) DRY_RUN=0 ;;
  *) echo "Usage: $0 --dry-run | --execute" >&2; exit 2 ;;
esac

NAMESPACE="${DOCKERHUB_NAMESPACE:-gerardogve}"
declare -A OLD=(
  [cgi]="${ROLLBACK_CGI_IMAGE:-${NAMESPACE}/moosefs-cgi:4.58.3}"
  [metalogger]="${ROLLBACK_METALOGGER_IMAGE:-${NAMESPACE}/moosefs-metalogger:4.58.3}"
  [master]="${ROLLBACK_MASTER_IMAGE:-${NAMESPACE}/moosefs-master:4.58.3}"
  [chunkserver]="${ROLLBACK_CHUNKSERVER_IMAGE:-${NAMESPACE}/moosefs-chunkserver:4.58.3}"
)

ssh_mgr() { timeout 60 ssh -o BatchMode=yes "$MANAGER" "$@"; }
update_service() {
  local svc="$1" ref="$2" wait_s="${3:-5}"
  echo "--- rolling back $svc -> $ref"
  if [ "$DRY_RUN" -eq 0 ]; then
    ssh_mgr "docker service update --image '$ref' --force '$svc' >/dev/null"
    sleep "$wait_s"
  fi
}

echo "WARNING: this rolls image digests back to 4.58.3; it does not restore metadata archives." >&2
read -r -a chunkserver_services <<< "${CHUNKSERVER_SERVICES:-${CHUNKSERVER1_SERVICE:-mfschunkserver1_mfschunkserver1} ${CHUNKSERVER2_SERVICE:-mfschunkserver2_mfschunkserver2} ${CHUNKSERVER3_SERVICE:-mfschunkserver3_mfschunkserver3}}"
for svc in "${chunkserver_services[@]}"; do
  [ -n "$svc" ] && update_service "$svc" "${OLD[chunkserver]}" 8
done
update_service "${MASTER_SERVICE:-mfsmaster_mfsmaster}" "${OLD[master]}" 8
read -r -a metalogger_services <<< "${METALOGGER_SERVICES:-${METALOGGER1_SERVICE:-mfsmetalogger1_mfsmetalogger1} ${METALOGGER2_SERVICE:-mfsmetalogger2_mfsmetalogger2} ${METALOGGER3_SERVICE:-mfsmetalogger3_mfsmetalogger3}}"
for svc in "${metalogger_services[@]}"; do
  [ -n "$svc" ] && update_service "$svc" "${OLD[metalogger]}" 5
done
update_service "${CGI_SERVICE:-mfscgiserver_mfscgiserver}" "${OLD[cgi]}" 5
echo "Rollback complete (images only)."
