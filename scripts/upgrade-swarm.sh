#!/usr/bin/env bash
# Safe, ordered upgrade of the MooseFS Docker Swarm services to 4.59.2 (image tag 2.1).
# Runs from this workstation over SSH (aliases in ~/.ssh/config); no passwords stored.
#
# Usage:
#   ./scripts/upgrade-swarm.sh --dry-run
#   ./scripts/upgrade-swarm.sh --execute
#
# Order follows MooseFS upgrade rules (metalogger >= master >= chunkserver >= client,
# GUI >= master) with a pre-upgrade metadata backup and chunk-health preflight.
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
TARGET_VERSION="${MOOSEFS_TARGET_VERSION:-4.59.2}"
TARGET_TAG="${IMAGE_TAG:-2.1}"
declare -A IMG=(
  [cgi]="${MOOSEFS_CGI_IMAGE:-${NAMESPACE}/moosefs-cgi:${TARGET_TAG}}"
  [metalogger]="${MOOSEFS_METALOGGER_IMAGE:-${NAMESPACE}/moosefs-metalogger:${TARGET_TAG}}"
  [master]="${MOOSEFS_MASTER_IMAGE:-${NAMESPACE}/moosefs-master:${TARGET_TAG}}"
  [chunkserver]="${MOOSEFS_CHUNKSERVER_IMAGE:-${NAMESPACE}/moosefs-chunkserver:${TARGET_TAG}}"
)

ssh_mgr() { timeout 60 ssh -o BatchMode=yes "$MANAGER" "$@"; }
cli() {
  local args=""
  printf -v args ' %q' "$@"
  local cgisvc="${CGI_SERVICE:-mfscgiserver_mfscgiserver}"
  ssh_mgr "c=\$(docker ps --filter 'label=com.docker.swarm.service.name=${cgisvc}' --format '{{.Names}}'|head -1); [ -n \"\$c\" ] || exit 1; docker exec \"\$c\" mfscli -H mfsmaster${args}"
}

echo "=== 1/5 Preflight: chunk health and connected servers ==="
cli -SIG | head -2
echo "--- connected chunkservers"
cli -SCS
echo "--- connected metaloggers"
cli -SMB
echo "--- chunk matrix"
cli -SIC | head -6
if cli -SIC | grep -qE 'chunkclass (missing|endangered|undergoal):[[:space:]]+[1-9]'; then
  echo "ERROR: missing/endangered/undergoal chunks present; wait for replication before upgrading" >&2
  exit 1
fi

echo "=== 2/5 Backup master, metalogger and chunkserver metadata ==="
if [ "$DRY_RUN" -eq 0 ]; then
  stamp="$(date +%Y%m%d-%H%M%S)"
  backup_manifest="/tmp/moosefs-upgrade-${stamp}.manifest"
  printf 'stamp=%s\n' "$stamp" > "$backup_manifest"

  backup_on_host() {
    local host="$1" user="$2"; shift 2
    timeout 120 ssh -o BatchMode=yes "$host" sudo bash -s -- "$stamp" "${SWARM_BACKUP_ROOT:-/moosefs-backups}" "$@" <<'EOF'
set -euo pipefail
stamp="$1"; backup_root="$2"; shift 2
backup_dir="${backup_root}/${stamp}"
mkdir -p "$backup_dir"
for src in "$@"; do
  [ -d "$src" ] || continue
  name="$(basename "$src")"
  tar -czf "$backup_dir/${HOSTNAME}-${name}.tar.gz" -C "$(dirname "$src")" "$name"
  echo "  backed up $src -> $backup_dir/${HOSTNAME}-${name}.tar.gz"
done
EOF
  }

  for n in 1 2 3; do
    host_var="BACKUP${n}_HOST"; user_var="BACKUP${n}_USER"; paths_var="BACKUP${n}_PATHS"
    host="${!host_var:-}"; user="${!user_var:-}"; paths="${!paths_var:-}"
    [ -n "$host" ] || continue
    [ -n "$paths" ] || { echo "ERROR: ${paths_var} is empty for host $host" >&2; exit 1; }
    echo "  $host: metadata backup"
    IFS=: read -r -a dirs <<< "$paths"
    backup_on_host "$host" "$user" "${dirs[@]}"
  done

  echo "  saved backup manifest: $backup_manifest"
else
  echo "  [dry-run] would backup all master/metalogger/chunkserver metadata directories on their nodes"
fi

update_service() {
  local svc="$1" ref="$2" wait_s="${3:-${CHUNKSERVER_WAIT_SECONDS:-8}}"
  echo "--- updating $svc -> $ref"
  if [ "$DRY_RUN" -eq 0 ]; then
    ssh_mgr "docker service update --image '$ref' --force '$svc' >/dev/null"
    sleep "$wait_s"
  fi
}

wait_for_version() {
  local target="$1" tries="${2:-${WAIT_ATTEMPTS:-60}}"
  for ((i=0; i<tries; i++)); do
    if cli -SIG | grep -q "master version[[:space:]]*${target}"; then return 0; fi
    sleep 3
  done
  echo "ERROR: master did not reach version $target" >&2; return 1
}

wait_for_cs_version() {
  local node="$1" target="$2" tries="${3:-${WAIT_ATTEMPTS:-60}}"
  for ((i=0; i<tries; i++)); do
    if cli -SCS | grep -E "^chunkservers:[[:space:]]+${node}[[:space:]]" | grep -q "$target"; then return 0; fi
    sleep 3
  done
  echo "ERROR: chunkserver $node did not reconnect with version $target" >&2; return 1
}

echo "=== 3/5 Upgrading CGI/CLI, then metaloggers (must be >= master) ==="
update_service "${CGI_SERVICE:-mfscgiserver_mfscgiserver}" "${IMG[cgi]}" 5
read -r -a metalogger_services <<< "${METALOGGER_SERVICES:-${METALOGGER1_SERVICE:-mfsmetalogger1_mfsmetalogger1} ${METALOGGER2_SERVICE:-mfsmetalogger2_mfsmetalogger2} ${METALOGGER3_SERVICE:-mfsmetalogger3_mfsmetalogger3}}"
for svc in "${metalogger_services[@]}"; do
  [ -n "$svc" ] && update_service "$svc" "${IMG[metalogger]}" 5
done

echo "=== 4/5 Upgrading master ==="
update_service "${MASTER_SERVICE:-mfsmaster_mfsmaster}" "${IMG[master]}" 8
[ "$DRY_RUN" -eq 1 ] || wait_for_version "$TARGET_VERSION"

echo "=== 5/5 Upgrading chunkservers one by one ==="
read -r -a chunkserver_services <<< "${CHUNKSERVER_SERVICES:-${CHUNKSERVER1_SERVICE:-mfschunkserver1_mfschunkserver1} ${CHUNKSERVER2_SERVICE:-mfschunkserver2_mfschunkserver2} ${CHUNKSERVER3_SERVICE:-mfschunkserver3_mfschunkserver3}}"
read -r -a chunkserver_nodes <<< "${CHUNKSERVER_NODES:-${CHUNKSERVER1_NODE:-node1} ${CHUNKSERVER2_NODE:-node2} ${CHUNKSERVER3_NODE:-node3}}"
[ "${#chunkserver_services[@]}" -eq "${#chunkserver_nodes[@]}" ] || { echo "ERROR: CHUNKSERVER_SERVICES and CHUNKSERVER_NODES must contain the same number of entries" >&2; exit 1; }
for i in "${!chunkserver_services[@]}"; do
  svc="${chunkserver_services[$i]}"; node="${chunkserver_nodes[$i]}"
  [ -n "$svc" ] || continue
  update_service "$svc" "${IMG[chunkserver]}" 8
  [ "$DRY_RUN" -eq 1 ] || wait_for_cs_version "$node" "$TARGET_VERSION"
done

echo "=== Final cluster status ==="
cli -SIG | head -2
cli -SMB
cli -SCS
cli -SIC | head -6
if [ "$DRY_RUN" -eq 1 ]; then
  echo "Dry-run complete. No services changed. Run with --execute when ready."
else
  echo "Upgrade complete. Next: ./scripts/test-moosefs-sftp.sh"
fi
