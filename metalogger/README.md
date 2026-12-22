# gerardogve/moosefs-metalogger

> **Docker Hub short description:** MooseFS 4.59.2 metalogger (metadata backup server), multi-arch (amd64/arm64)

| | |
| --- | --- |
| **Tags** | `2.1`, `latest` |
| **Architectures** | `linux/amd64`, `linux/arm64` (multi-platform manifest list) |
| **MooseFS version** | `4.59.2-1` (pinned via `ARG MOOSEFS_VERSION`) |
| **Base image** | `debian:bookworm-slim` |
| **Source / issues** | [CoFVe/moosefs-docker-swarm](https://github.com/CoFVe/moosefs-docker-swarm) |
| **License** | GPL-3.0 |

## What is this image?

The MooseFS **metalogger** continuously downloads metadata backups and changelogs from the master. It provides a hot standby copy of the filesystem metadata that can be used to recover or rebuild a master.

This image installs the official `moosefs-metalogger` package from `repository.moosefs.com`, pinned to **4.59.2-1**, and runs `mfsmetalogger -f` in the foreground.

## Quick start

```bash
docker pull gerardogve/moosefs-metalogger:2.1

docker run -d --name mfsmetalogger \
  -v "$(pwd)/data/metalogger/meta:/var/lib/mfs" \
  -e MFS_METALOGGER_CONFIG="$(base64 -w0 <<< 'MASTER_HOST = mfsmaster')" \
  gerardogve/moosefs-metalogger:2.1
```

By default the daemon connects to `mfsmaster` (configurable in `/etc/mfs/mfsmetalogger.cfg` or via `MFS_METALOGGER_CONFIG`).

## Volumes

| Path | Description |
| --- | --- |
| `/var/lib/mfs` | Downloaded metadata backups and changelogs — **must be persistent** |
| `/etc/mfs/mfsmetalogger.cfg` | Optional config, generated from `MFS_METALOGGER_CONFIG` |

## Environment variables

| Variable | Default | Description |
| --- | --- | --- |
| `MFS_ENV` | `PROD` | Informational environment label (`TEST` / `PROD`) |
| `MFS_METALOGGER_CONFIG` | _(unset)_ | Base64-encoded `mfsmetalogger.cfg` template; decoded and expanded with `envsubst` before startup |

## Startup behavior

`/usr/local/bin/entrypoint.sh` sets `MFS_ENV`, runs `chown -R mfs:mfs /var/lib/mfs`, writes `/etc/mfs/mfsmetalogger.cfg` if `MFS_METALOGGER_CONFIG` is provided, then `exec mfsmetalogger -f`.

## Upgrade & rollback

Upgrade the metalogger **before** the master — the compatibility rule is **metalogger ≥ master**, so the backup server must never run an older version than the master. On rollback, the metalogger is downgraded **after** the master. The repository scripts `./update.sh` and `./rollback.sh` handle this automatically.

## Docker Compose example

```yaml
services:
  mfsmaster:
    image: gerardogve/moosefs-master:2.1
    hostname: mfsmaster
    restart: unless-stopped
    volumes:
      - ./data/master/meta:/var/lib/mfs

  mfsmetalogger:
    image: gerardogve/moosefs-metalogger:2.1
    restart: unless-stopped
    environment:
      MFS_ENV: PROD
      # MFS_METALOGGER_CONFIG: <base64-encoded mfsmetalogger.cfg>
    volumes:
      - ./data/metalogger/meta:/var/lib/mfs
    depends_on:
      - mfsmaster
```

Metadata is written to `/var/lib/mfs` and must be persistent; back it up regularly.
