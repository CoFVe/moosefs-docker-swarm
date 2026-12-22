#!/usr/bin/env bash
# Test /mnt/moosefs availability and SFTP read/write/delete on every Swarm node.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
[ -f "$ROOT_DIR/.env" ] && set -a && source "$ROOT_DIR/.env" && set +a

if [ -n "${SFTP_TARGETS:-}" ]; then
  read -r -a TARGETS <<< "$SFTP_TARGETS"
else
  echo "No SFTP_TARGETS configured. Copy .env.example to .env and set SFTP_TARGETS." >&2
  exit 2
fi

STAMP="$(date +%Y%m%d-%H%M%S)-$$"
REMOTE=".moosefs-sftp-access-test-${STAMP}.txt"
LOCAL="/tmp/moosefs-sftp-test-${STAMP}.txt"
printf 'MooseFS SFTP access test %s\n' "$STAMP" > "$LOCAL"
trap 'rm -f "$LOCAL" /tmp/moosefs-sftp-back-${STAMP}.txt' EXIT

failed=0
for spec in "${TARGETS[@]}"; do
  host="${spec%%:*}"
  user="${spec##*:}"
  echo "=== $host ($user) ==="

  if ! timeout 20 ssh -o BatchMode=yes "$host" 'bash -s' <<'EOF'
set -e
mountpoint -q /mnt/moosefs
findmnt -n -t fuse,fuse.mfs /mnt/moosefs >/dev/null 2>&1 || true
[ -r /mnt/moosefs ] && [ -w /mnt/moosefs ]
EOF
  then
    echo "FAIL: SSH mount check"
    failed=1
    continue
  fi

  batch=$(mktemp)
  cat > "$batch" <<EOF
cd /mnt/moosefs
put $LOCAL $REMOTE
get $REMOTE /tmp/moosefs-sftp-back-${STAMP}.txt
rm $REMOTE
EOF
  if timeout 30 sftp -o BatchMode=yes -b "$batch" "$host" >/dev/null 2>&1; then
    if [ -f "$(printf '/tmp/moosefs-sftp-back-%s.txt' "$STAMP")" ] && cmp -s "$LOCAL" "$(printf '/tmp/moosefs-sftp-back-%s.txt' "$STAMP")"; then
      echo "PASS: mounted and SFTP put/get/rm verified"
    else
      echo "FAIL: downloaded file did not match"
      failed=1
    fi
  else
    echo "FAIL: SFTP put/get/rm"
    failed=1
  fi
  rm -f "$batch"
done

if [ "$failed" -ne 0 ]; then
  echo "SFTP accessibility test FAILED" >&2
  exit 1
fi
echo "All four /mnt/moosefs mounts pass SFTP write/read/delete tests"
