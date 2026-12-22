#!/usr/bin/env bash
# Apply short descriptions and full overviews (image cards) to the Docker Hub
# repositories listed in dockerhub/descriptions.json.
#
# Docker Hub requires a Hub session JWT (username + password) for description
# edits; a registry PAT (dckr_pat_*) only grants image pull/push.
#
# Usage:
#   DOCKERHUB_USERNAME=gerardogve DOCKERHUB_PASSWORD=... ./dockerhub/apply-overviews.sh
#   DOCKERHUB_SESSION_JWT=<jwt> ./dockerhub/apply-overviews.sh
#   ./dockerhub/apply-overviews.sh --dry-run

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

DRY_RUN=0
[ "${1:-}" = "--dry-run" ] && DRY_RUN=1

python3 - "$DRY_RUN" <<'PY'
import json, os, sys, urllib.request, urllib.error

dry_run = sys.argv[1] == "1"
cfg = json.load(open("dockerhub/descriptions.json"))
namespace = os.environ.get("DOCKERHUB_NAMESPACE", cfg["namespace"])

jwt = os.environ.get("DOCKERHUB_SESSION_JWT")
if not jwt and not dry_run:
    user = os.environ.get("DOCKERHUB_USERNAME")
    password = os.environ.get("DOCKERHUB_PASSWORD")
    if not user:
        import getpass
        user = input("Docker Hub username: ").strip()
    if not password:
        import getpass
        password = getpass.getpass("Docker Hub password: ")
    req = urllib.request.Request(
        "https://hub.docker.com/v2/users/login/",
        data=json.dumps({"username": user, "password": password}).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    jwt = json.load(urllib.request.urlopen(req))["token"]

for repo, info in cfg["repositories"].items():
    short = info["short_description"]
    full = open(info["readme"], encoding="utf-8").read()
    assert len(short) <= 100, f"{repo}: short description exceeds 100 characters"
    url = f"https://hub.docker.com/v2/repositories/{namespace}/{repo}/"
    print(f"{'DRY RUN: ' if dry_run else ''}Updating {namespace}/{repo}: short={short!r}, overview={len(full)} chars")
    if dry_run:
        continue
    req = urllib.request.Request(
        url,
        data=json.dumps({"description": short, "full_description": full}).encode(),
        headers={"Authorization": f"Bearer {jwt}", "Content-Type": "application/json"},
        method="PATCH",
    )
    try:
        res = json.load(urllib.request.urlopen(req))
        assert res.get("description") == short
        assert len(res.get("full_description") or "") == len(full)
    except urllib.error.HTTPError as e:
        sys.exit(f"ERROR updating {repo}: HTTP {e.code} {e.read().decode()[:300]}")
print("Done.")
PY
