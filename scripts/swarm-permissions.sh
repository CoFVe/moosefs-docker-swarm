#!/usr/bin/env bash
# Apply shared ACLs on MooseFS Swarm nodes so both the MooseFS container's
# mfs user (UID 100:GID 101) and the SFTP/FTP user (dietpi or nuc) can
# read/write existing and future files in bind-mounted directories.
#
# Run on each Swarm node (with sudo):
#   sudo ./scripts/swarm-permissions.sh dietpi /mnt/disk1/moosefs /docker/mfschunkserver1 /docker/metalogger1
#   sudo ./scripts/swarm-permissions.sh nuc /mnt/disk6/moosefs /docker/mfsmaster /docker/mfschunkserver2
#
# Optionally pass MooseFS config files to enable FILE_UMASK = 002 (takes effect
# after the corresponding container restarts):
#   sudo ./scripts/swarm-permissions.sh dietpi -c /docker/metalogger1/mfsmetalogger.cfg /mnt/disk3/moosefs ...

set -euo pipefail

FTP_USER="${1:?Usage: swarm-permissions.sh <dietpi|nuc> [-c <cfg>...] <shared-dir>...}"
shift

CONFIGS=()
while [ "${1:-}" = "-c" ]; do
  shift
  while [ $# -gt 0 ] && [[ "$1" == /* ]]; do
    CONFIGS+=("$1")
    shift
  done
done

id "$FTP_USER" >/dev/null 2>&1 || { echo "ERROR: user '$FTP_USER' not found" >&2; exit 1; }
command -v setfacl >/dev/null 2>&1 || { echo "ERROR: install acl (setfacl) first" >&2; exit 1; }

for cfg in "${CONFIGS[@]}"; do
  [ -f "$cfg" ] || { echo "SKIP (missing config): $cfg"; continue; }
  if ! grep -qE '^[[:space:]]*FILE_UMASK[[:space:]]*=' "$cfg"; then
    printf '\n# Allow group/SFTP write access to MooseFS files\nFILE_UMASK = 002\n' >> "$cfg"
    echo "SET FILE_UMASK=002 in $cfg"
  fi
  setfacl -m "u:${FTP_USER}:rw,u:100:rw,g:101:rw" "$cfg"
done

for target in "$@"; do
  [ -d "$target" ] || { echo "SKIP (missing): $target"; continue; }
  echo "== $target"
  # Parent mount points must allow UID 100 to traverse (e.g. /mnt/disk1 0700)
  parent="$(dirname "$target")"
  while [ "$parent" != "/" ]; do
    if [ -d "$parent" ] && ! sudo -u '#100' test -x "$parent" 2>/dev/null; then
      setfacl -m 'u:100:--x' "$parent"
      echo "   granted UID 100 traverse on $parent"
    fi
    parent="$(dirname "$parent")"
  done

  find "$target" -type f -exec setfacl -m "u:${FTP_USER}:rw,u:100:rw,g:101:rw" {} +
  find "$target" -type d -exec setfacl -m \
    "u:${FTP_USER}:rwx,u:100:rwx,g:101:rwx,d:u:${FTP_USER}:rwx,d:u:100:rwx,d:g:101:rwx" {} +

  f="${target}/.moosefs-perm-check-$$"
  trap 'rm -f "$f"' EXIT
  sudo -u '#100' sh -c "printf 'mfs' > '$f' && chmod 0664 '$f'"
  sudo -u "$FTP_USER" sh -c "printf 'ftp' >> '$f'"
  c="$(sudo -u "$FTP_USER" cat "$f")"
  rm -f "$f"
  trap - EXIT
  [ "$c" = "mfsftp" ] || { echo "WRITE TEST FAILED on $target" >&2; exit 1; }
  echo "   OK: UID 100 <-> ${FTP_USER} bidirectional write"
done
