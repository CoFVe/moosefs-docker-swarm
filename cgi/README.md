# gerardogve/moosefs-cgi

> **Docker Hub short description:** MooseFS 4.59.2 web GUI (mfsgui) and CLI, multi-arch (amd64/arm64)

| | |
| --- | --- |
| **Tags** | `2.1`, `latest` |
| **Architectures** | `linux/amd64`, `linux/arm64` (multi-platform manifest list) |
| **MooseFS version** | `4.59.2-1` (pinned via `ARG MOOSEFS_VERSION`) |
| **Base image** | `debian:bookworm-slim` |
| **Source / issues** | [CoFVe/moosefs-docker-swarm](https://github.com/CoFVe/moosefs-docker-swarm) |
| **License** | GPL-3.0 |

## What is this image?

The MooseFS **GUI** (`mfsgui`, the C-based HTTP GUI introduced in MooseFS 4) exposes cluster status, server health, chunk redundancy, and usage statistics on port `9425`. This image also ships `mfscli` (`/usr/bin/mfscli`), useful for scripting and health checks.

It installs the official `moosefs-gui` and `moosefs-cli` packages from `repository.moosefs.com`, pinned to **4.59.2-1**.

## Quick start

```bash
docker pull gerardogve/moosefs-cgi:2.1

docker run -d --name mfscgi \
  -p 9425:9425 \
  gerardogve/moosefs-cgi:2.1
```

Open **http://localhost:9425** in a browser. The GUI connects to `mfsmaster` by default; use `/etc/mfs/mfsgui.cfg` (or command arguments) to change `MASTER_HOST` / `MASTER_PORT`.

## Ports

| Port | Purpose |
| --- | --- |
| `9425` | HTTP web GUI |

## Configuration

| File / setting | Description |
| --- | --- |
| `/etc/mfs/mfsgui.cfg` | Bind address, port, `MASTER_HOST`, `MASTER_PORT` |
| `MASTER_HOST`, `MASTER_PORT` | Can be passed to `/usr/sbin/mfsgui` (e.g. `command: ["/usr/sbin/mfsgui", "-f", "start", "-H", "mfsmaster"]`) |

## Startup behavior

```bash
CMD ["/usr/sbin/mfsgui", "-f", "start"]
```

`-f` keeps the process in the foreground (no daemonization) so Docker can manage its lifecycle.

## Useful commands inside the container

```bash
docker exec mfscgi mfscli -H mfsmaster -SIG     # cluster summary
docker exec mfscgi mfscli -H mfsmaster -SCS     # connected chunkservers
docker exec mfscgi mfscli -H mfsmaster -SIC     # chunk redundancy matrix
```

## Upgrade & rollback

The GUI should match or exceed the master version. During an upgrade `./update.sh` recreates the CGI container **first**; during a rollback `./rollback.sh` recreates it **last**. Both scripts also snapshot master metadata before touching any container.

## Docker Compose example

```yaml
services:
  mfsmaster:
    image: gerardogve/moosefs-master:2.1
    hostname: mfsmaster
    restart: unless-stopped
    volumes:
      - ./data/master/meta:/var/lib/mfs

  mfscgi:
    image: gerardogve/moosefs-cgi:2.1
    restart: unless-stopped
    ports:
      - "9425:9425"
    depends_on:
      - mfsmaster
```

Open `http://<host>:9425`. For a Docker Swarm deployment, publish port `9425` through the routing mesh or a reverse proxy.
