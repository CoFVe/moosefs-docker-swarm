# gerardogve/moosefs-chunkserver

> **Docker Hub short description:** MooseFS 4.59.2 chunkserver, multi-arch (amd64/arm64)

| | |
| --- | --- |
| **Tags** | `2.1`, `latest` |
| **Architectures** | `linux/amd64`, `linux/arm64` (multi-platform manifest list) |
| **MooseFS version** | `4.59.2-1` (pinned via `ARG MOOSEFS_VERSION`) |
| **Base image** | `debian:bookworm-slim` |
| **Source / issues** | [CoFVe/moosefs-docker-swarm](https://github.com/CoFVe/moosefs-docker-swarm) |
| **License** | GPL-3.0 |

## What is this image?

A MooseFS **chunkserver** stores data chunks on local disks and serves them to clients under the direction of the master. Version 4.59.2 includes the fix for background chunk testing (data integrity verification scans).

The image installs the official `moosefs-chunkserver` package from `repository.moosefs.com`, pinned to **4.59.2-1**, and starts `mfschunkserver -f` in the foreground.

## Quick start

```bash
docker pull gerardogve/moosefs-chunkserver:2.1

docker run -d --name mfschunkserver1 \
  -p 9422:9422 \
  -v "$(pwd)/data/cs1/hdd0:/mnt/hdd0" \
  -v "$(pwd)/data/cs1/meta:/var/lib/mfs" \
  gerardogve/moosefs-chunkserver:2.1
```

Mount one host directory per disk under `/mnt/hdd0` … `/mnt/hdd7`; add them to `mfshdd.cfg` via `/etc/mfs/mfshdd.cfg`. For a full cluster use the [docker-compose.yml](https://github.com/CoFVe/moosefs-docker-swarm/blob/main/docker-compose.yml).

## Ports

| Port | Purpose |
| --- | --- |
| `9422` | Chunk data transfer (clients and other chunkservers) |

## Volumes

| Path | Description |
| --- | --- |
| `/mnt/hdd0` … `/mnt/hdd7` | Chunk storage disks; `/mnt/hddN/mfs` is created automatically on startup |
| `/var/lib/mfs` | Chunkserver state / local metadata |
| `/etc/mfs/mfshdd.cfg` | Optional list of mounted disk paths (one per line) |

## Startup behavior

`/usr/local/bin/entrypoint.sh` (created at image build time) fails fast with `set -e`, then:

```bash
mkdir -p /mnt/hdd{0..7}/mfs
chown -R mfs:mfs /mnt/hdd{0..7} /var/lib/mfs
exec mfschunkserver -f
```

The daemon itself runs as the `mfs` user (default `WORKING_USER=mfs`).

## Upgrade & rollback

Upgrade chunkservers **one at a time**, waiting for chunk registration to finish after each restart (check the GUI "Servers" tab or `mfscli -SCS`). Compatibility rule: **master ≥ chunkserver ≥ client**, so never run a newer chunkserver against an older master.

`./update.sh 2.1` and `./rollback.sh <previous-tag>` in the repository perform the rolling restarts in the correct order.

## Docker Compose example

```yaml
services:
  mfschunkserver:
    image: gerardogve/moosefs-chunkserver:2.1
    restart: unless-stopped
    volumes:
      - ./data/chunkserver/meta:/var/lib/mfs
      - /mnt/disk1/moosefs:/mnt/hdd0
      - /mnt/disk2/moosefs:/mnt/hdd1
      - /mnt/disk3/moosefs:/mnt/hdd2
    ports:
      - "9422:9422"
```

Mount one persistent disk per `/mnt/hddN` path and configure `/etc/mfs/mfschunkserver.cfg` or `/etc/mfs/mfshdd.cfg` as needed.
