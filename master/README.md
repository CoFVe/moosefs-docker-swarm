# gerardogve/moosefs-master

> **Docker Hub short description:** MooseFS 4.59.2 master metadata server, multi-arch (amd64/arm64)

| | |
| --- | --- |
| **Tags** | `2.1`, `latest` |
| **Architectures** | `linux/amd64`, `linux/arm64` (multi-platform manifest list) |
| **MooseFS version** | `4.59.2-1` (pinned via `ARG MOOSEFS_VERSION`) |
| **Base image** | `debian:bookworm-slim` |
| **Source / issues** | [CoFVe/moosefs-docker-swarm](https://github.com/CoFVe/moosefs-docker-swarm) |
| **License** | GPL-3.0 |

## What is this image?

The MooseFS **master** is the central metadata server of a MooseFS 4 cluster. It keeps the filesystem namespace, manages chunkservers and clients, and persists metadata in `/var/lib/mfs` (`metadata.mfs`, `metadata.mfs.back`, `changelog.*.mfs`). Always back up this directory before upgrading.

This image installs the official `moosefs-master` package from `repository.moosefs.com` (MooseFS 4 apt repository), pinned to **4.59.2-1**, and runs it with the daemon's default `WORKING_USER=mfs`.

## Quick start

```bash
docker pull gerardogve/moosefs-master:2.1

docker run -d --name mfsmaster --hostname mfsmaster \
  -p 9419:9419 -p 9420:9420 -p 9421:9421 \
  -e MFS_ENV=TEST \
  -v "$(pwd)/data/master/meta:/var/lib/mfs" \
  gerardogve/moosefs-master:2.1
```

For the repository example cluster (master + CGI + metalogger + 3 chunkservers + client) use the [docker-compose.yml](https://github.com/CoFVe/moosefs-docker-swarm/blob/main/docker-compose.yml) or `./install.sh` from the repository.

## Ports

| Port | Purpose |
| --- | --- |
| `9419` | Metalogger / metadata backup connections |
| `9420` | Chunkserver connections |
| `9421` | Client (`mfsmount` / `mfscli`) connections |

## Volumes

| Path | Description |
| --- | --- |
| `/var/lib/mfs` | Master metadata (`metadata.mfs`, `metadata.mfs.back`, `changelog.*.mfs`) — **must be persistent** |
| `/etc/mfs/mfsmaster.cfg` | Optional config, generated from `MFS_MASTER_CONFIG` |

## Environment variables

| Variable | Default | Description |
| --- | --- | --- |
| `MFS_ENV` | `PROD` | `TEST` allows creating an empty `metadata.mfs` on first start; `PROD` refuses to start without valid metadata (restores from `metadata.mfs.back` / changelogs when present) |
| `MFS_MASTER_CONFIG` | _(unset)_ | Base64-encoded `mfsmaster.cfg` template. Decoded, expanded with `envsubst`, and written to `/etc/mfs/mfsmaster.cfg` |

## Startup behavior

`/usr/sbin/master.sh` runs before `mfsmaster -f`:

1. `chown -R mfs:mfs /var/lib/mfs`.
2. If `MFS_MASTER_CONFIG` is set, base64-decode + `envsubst` into `/etc/mfs/mfsmaster.cfg`.
3. Start with existing `metadata.mfs`, or restore with `mfsmaster -a -f` from `metadata.mfs.back.1` + `changelog.0.mfs`, or create an empty metadata file in `MFS_ENV=TEST`.

## Upgrade & rollback

MooseFS compatibility rule: **metalogger ≥ master ≥ chunkserver ≥ client**, and the GUI should match or exceed the master. Upgrade order: backup metadata → CGI → metalogger → master → chunkservers one by one → client. Use `./update.sh 2.1` and `./rollback.sh <previous-tag>` from the repo, which implement this order and snapshot metadata automatically.

See the [MooseFS upgrade guide](https://moosefs.com/blog/upgrading-to-moosefs-4-a-comprehensive-guide.html).

## Docker Compose example

```yaml
services:
  mfsmaster:
    image: gerardogve/moosefs-master:2.1
    hostname: mfsmaster
    restart: unless-stopped
    environment:
      MFS_ENV: PROD
      # MFS_MASTER_CONFIG: <base64-encoded mfsmaster.cfg>
    volumes:
      - ./data/master/meta:/var/lib/mfs
    ports:
      - "9419:9419"
      - "9420:9420"
      - "9421:9421"
```

For a complete cluster, also start the CGI, metalogger and one or more chunkservers. A complete Compose topology is in [docker-compose.yml](https://github.com/CoFVe/moosefs-docker-swarm/blob/main/docker-compose.yml).
