# moosefs-docker-swarm

Docker-based deployment for a MooseFS 4 cluster, with multi-platform container images and optional Docker Swarm lifecycle tooling.

- MooseFS version in images: `4.59.2-1`
- Container release tag: `2.1`, also published as `latest`
- Platforms: `linux/amd64` and `linux/arm64`
- Base image: `debian:bookworm-slim`
- License: GPL-3.0

This repository is a **scale-neutral template**, not a lock to the author's hardware:

- the standalone Compose file is a three-chunkserver example and can be reduced or expanded by adding/removing services and host volumes
- the Swarm scripts accept space-separated `METALOGGER_SERVICES`, `CHUNKSERVER_SERVICES`, and matching `CHUNKSERVER_NODES` lists
- `SFTP_TARGETS` accepts any number of SSH/SFTP targets
- metadata backup entries can be added as `BACKUP1_*`, `BACKUP2_*`, and `BACKUP3_*`
- Docker service names, image registry, nodes, users, mount paths, and replica count are local `.env` or stack-template choices

The images are intended to match the upstream [MooseFS 4.59.2 release](https://github.com/moosefs/moosefs/releases/tag/v4.59.2). This repository is a fork and modernization of [CoFVe/moosefs-docker-swarm](https://github.com/CoFVe/moosefs-docker-swarm).

## Included images

| Image purpose | Default local build context | Required published registry path |
| --- | --- | --- |
| Master / metadata server | `master/` | `${DOCKERHUB_NAMESPACE}/moosefs-master` |
| CGI / web GUI and CLI | `cgi/` | `${DOCKERHUB_NAMESPACE}/moosefs-cgi` |
| Chunkserver | `chunkserver/` | `${DOCKERHUB_NAMESPACE}/moosefs-chunkserver` |
| Metalogger | `metalogger/` | `${DOCKERHUB_NAMESPACE}/moosefs-metalogger` |

All four Dockerfiles pin the package version with `ARG MOOSEFS_VERSION=4.59.2-1`. Override it when building by passing `--build-arg MOOSEFS_VERSION=...`.

A local client context is available in `moosefs-client/`. It includes MooseFS FUSE3 support, but is not required for the three server roles and CGI GUI.

## Prerequisites

### Standalone Docker Compose

- Docker Engine with Docker Compose v2
- At least 2 GiB RAM and 10 GiB disk for a test cluster
- FUSE3 and `/dev/fuse` on the client host if using `mfsclient`
- Persistent host paths for metadata and chunk storage

### Docker Swarm

- A manager and worker nodes joined to the same Swarm
- SSH key-based access from an administration workstation
- One or more nodes labeled for placement, matching `placement.constraints` in your own stack templates
- Persistent bind-mounted paths for `/var/lib/mfs`, `/etc/mfs`, and chunk disks
- `acl` utilities (`setfacl`) if using shared host/SFTP write permissions

## Configuration

Copy the environment example and adjust it before running deployment or Swarm automation:

```bash
cp .env.example .env
chmod 600 .env
```

Important variables:

| Variable | Purpose |
| --- | --- |
| `DOCKERHUB_NAMESPACE` | Registry namespace used by Compose/build scripts; default `gerardogve` |
| `IMAGE_TAG` | Image tag; default `2.1` |
| `SWARM_MANAGER_HOST` | SSH alias for the Swarm manager |
| `SFTP_TARGETS` | Space-separated `ssh-alias:ssh-user` entries for mount verification |
| `BACKUP1_HOST`, `BACKUP1_PATHS` | Optional metadata backup host and colon-separated host paths |
| `CGI_SERVICE`, `MASTER_SERVICE`, `METALOGGER_SERVICES`, `CHUNKSERVER_SERVICES`, `CHUNKSERVER_NODES` | Existing Docker Swarm service names and one node name per chunkserver service |
| `MOOSEFS_*_IMAGE` | Optional exact target image references or digests |
| `ROLLBACK_*_IMAGE` | Optional exact rollback image references or digests |

`.env` is ignored by Git. Never put Docker Hub passwords, API keys, SSH private keys, or credentials in it or commit it.

## Standalone Docker Compose installation

The Compose file is one example topology: master, CGI, metalogger, four chunkservers, and a FUSE client. For a smaller or larger cluster, add or remove `mfschunkserverN` entries and their matching `/mnt/hddN` bind mounts; set the master/CGI/metalogger addresses and disk paths to match the target host.


1. Review `docker-compose.yml` and set the `MFS_ENV`, metadata volumes, chunk disks, and network address space needed by your host.
2. Keep only persistent volumes on storage you want to preserve:

   - Master: `/var/lib/mfs`
   - Metalogger: `/var/lib/mfs`
   - Chunkservers: `/mnt/hdd0` through `/mnt/hdd7` and `/var/lib/mfs`

3. Start the cluster:

```bash
./install.sh
```

With an explicitly selected namespace/tag:

```bash
DOCKERHUB_NAMESPACE=myorg IMAGE_TAG=2.1 ./install.sh
```

The GUI should be available on `http://<host>:9425`.

Useful lifecycle commands:

```bash
./update.sh 2.1       # Pull and update all Compose services safely
./rollback.sh 2.0.1   # Roll back and restore the matching metadata backup
```

Environment overrides include:

- `COMPOSE_FILE`: alternate Compose file
- `STATE_FILE`: local deployed-tag record
- `BACKUP_DIR`: local metadata backup directory
- `MASTER_META_DIR`: master metadata bind-mount source
- `CS_WAIT`: seconds between chunkserver restarts
- `MASTER_WAIT`: seconds allowed for the master to open port `9421`
- `FORCE=1`: recreate containers even if the target tag matches
- `CONFIRM=1`: permit rollback without an available metadata backup
- `RESTORE_FROM=<dir>`: restore a specific backup directory

### Master configuration

Set `MFS_MASTER_CONFIG` to a base64-encoded `mfsmaster.cfg` template. The entrypoint expands environment variables with `envsubst`, then writes it to `/etc/mfs/mfsmaster.cfg`.

Set `MFS_ENV=TEST` only for first-start test metadata. `PROD` is safer and is the default. Back up `/var/lib/mfs` before every major upgrade or rollback.

### Chunkserver storage

The chunkserver entrypoint creates `/mnt/hdd{0..7}/mfs`, changes ownership to `mfs:mfs`, and starts `mfschunkserver -f`. Configure disks with `/etc/mfs/mfshdd.cfg` or mount each host disk under a corresponding `/mnt/hddN` path.

Never replace, format, or remove a chunk disk while the chunkserver is active unless you understand the data-loss implications.

## Docker Swarm operations

Create and maintain an environment file:

```bash
cp .env.example .env
chmod 600 .env
```

Configure at minimum:

```ini
DOCKERHUB_NAMESPACE=myorg
IMAGE_TAG=2.1
SWARM_MANAGER_HOST=my-manager-ssh-alias
SFTP_TARGETS="node1-ssh-alias:user1 node2-ssh-alias:user2"
CGI_SERVICE=mfscgiserver
MASTER_SERVICE=mfsmaster
METALOGGER1_SERVICE=mfsmetalogger1
CHUNKSERVER1_SERVICE=mfschunkserver1
CHUNKSERVER1_NODE=node-name-returned-by-mfscli
```

If a Swarm service name differs, set the matching `*_SERVICE` variable. Use SSH config aliases and key-based authentication for automation.

### Preflight and upgrade

Preview first:

```bash
./scripts/upgrade-swarm.sh --dry-run
```

Execute only after confirming:

- no missing/endangered/undergoal chunks
- at least one healthy master
- all metaloggers connected
- all chunkservers stable and reachable
- metadata and chunk metadata have been backed up
- low-I/O / maintenance window is appropriate

```bash
./scripts/upgrade-swarm.sh --execute
```

The script upgrades in this order:

1. CGI/CLI/GUI
2. Metaloggers
3. Master
4. Chunkservers one at a time

It checks the master and chunkserver versions after service changes. Backup locations are controlled by `BACKUP*_HOST`, `BACKUP*_PATHS`, and `SWARM_BACKUP_ROOT`.

### Rollback

Preview:

```bash
./scripts/rollback-swarm.sh --dry-run
```

Execute:

```bash
./scripts/rollback-swarm.sh --execute
```

Rollback updates services in reverse order. It does **not** restore metadata automatically. Restoring old metadata after a failed upgrade requires a separate, carefully verified plan and an appropriate stop/restore procedure.

Set exact old references with `ROLLBACK_CGI_IMAGE`, `ROLLBACK_MASTER_IMAGE`, `ROLLBACK_METALOGGER_IMAGE`, and `ROLLBACK_CHUNKSERVER_IMAGE`.

### Verify cluster health

From a manager or the CGI container:

```bash
c=$(docker ps --filter label=com.docker.swarm.service.name=mfscgiserver --format '{{.Names}}' | head -1)
docker exec "$c" mfscli -H mfsmaster -SIG
docker exec "$c" mfscli -H mfsmaster -SCS
docker exec "$c" mfscli -H mfsmaster -SMB
docker exec "$c" mfscli -H mfsmaster -SIC
docker exec "$c" mfscli -H mfsmaster -SMD
```

Expected after a successful 4.59.2 upgrade:

- master version `4.59.2`
- all chunkservers report `4.59.2` and `Normal`
- all expected metaloggers connected
- no missing, endangered, or undergoal chunks

Verify `/mnt/moosefs` over SFTP on every configured target:

```bash
./scripts/test-moosefs-sftp.sh
```

The test creates, uploads, downloads, compares, and deletes a temporary file.

## Shared permissions and SFTP

Containers run as `mfs` UID `100` / GID `101`. When host bind mounts are owned by another UID, ACLs are the safest way to let both the container and an FTP/SFTP user modify files.

On each host running MooseFS metadata or chunk data:

```bash
sudo ./scripts/swarm-permissions.sh <sftp-user> \
  /mnt/disk1/moosefs /mnt/disk2/moosefs \
  /docker/mfschunkserver1 /docker/metalogger1
```

Add `-c` followed by config paths to set `FILE_UMASK = 002`:

```bash
sudo ./scripts/swarm-permissions.sh <sftp-user> \
  -c /docker/metalogger1/mfsmetalogger.cfg \
  /mnt/disk1/moosefs /docker/metalogger1
```

Apply ACLs on both existing files/directories and future files. Restart the affected daemon after changing `FILE_UMASK`.

No FTP/SFTP credentials are required by the repo. SSH/SFTP credentials and keys remain on the administration machine and node configuration.

## Publishing Docker images

GitHub Actions workflows publish under the repository variable `DOCKERHUB_NAMESPACE` (default `gerardogve`) and require the secret `DOCKERHUB_TOKEN`.

Configure the GitHub repository with:

- Secret: `DOCKERHUB_TOKEN`, a Docker Hub access token with write access
- Variable: `DOCKERHUB_NAMESPACE`, your Docker Hub namespace

A separate Docker Hub Hub-password or session JWT is required only if you use `dockerhub/apply-overviews.sh`; a registry PAT cannot edit repository overviews.

Build locally:

```bash
export DOCKERHUB_NAMESPACE=myorg
./cgi/build.sh
./chunkserver/build.sh
./master/build.sh
./metalogger/build.sh
```

Build scripts support `VERSION_TAG`, `PLATFORMS`, and `BUILDER`. Multi-platform buildx requires a container or remote buildx driver and a logged-in Docker Hub account.

## Docker Hub image cards

Each server image directory contains a ready-to-paste Docker Hub `README.md` under `cgi/`, `chunkserver/`, `master/`, and `metalogger/`. The repository's Docker Hub descriptions and short descriptions are managed with `dockerhub/descriptions.json` and `dockerhub/apply-overviews.sh`.

## Repository layout

```text
.
├── cgi/                   # CGI GUI Dockerfile, build script, Docker Hub card
├── chunkserver/           # Chunkserver Dockerfile, build script, Docker Hub card
├── master/                # Master Dockerfile, build script, Docker Hub card
├── metalogger/            # Metalogger Dockerfile, build script, Docker Hub card
├── moosefs-client/        # Optional FUSE3 client image
├── .github/workflows/     # Multi-platform Docker Hub publishing workflows
├── scripts/
│   ├── upgrade-swarm.sh   # Ordered MooseFS 4 upgrade
│   ├── rollback-swarm.sh  # Ordered image rollback
│   ├── test-moosefs-sftp.sh
│   └── swarm-permissions.sh
├── dockerhub/             # Docker Hub overview/short-description tooling
├── docker-compose.yml
├── install.sh
├── update.sh
├── rollback.sh
├── lib.sh
├── .env.example
├── .env                   # Your ignored local configuration
├── data/                  # Ignored local persistent data
├── backups/               # Ignored local backups
└── LICENSE
```

## Troubleshooting

- **Master exits after loading metadata:** verify `/var/lib/mfs/metadata.mfs`, use `MFS_ENV=TEST` only for a disposable test cluster, and restore a valid backup.
- **Chunkserver cannot use storage:** verify mount points, `/var/lib/mfs` ownership, `/etc/mfs/mfshdd.cfg`, and disk access from the host.
- **Metalogger cannot back up metadata:** verify master port `9419`, hostnames/DNS, and `/var/lib/mfs` permissions.
- **GUI cannot reach master:** verify network connectivity and master port `9421`, plus `MFS_MASTER_CONFIG` or GUI configuration.
- **SFTP cannot modify old files:** re-run `swarm-permissions.sh` and set `FILE_UMASK = 002`; restart the daemon because an existing process may have already loaded `027`.
- **Buildx says multi-platform not supported:** create and select a `docker-container` or remote buildx builder.
- **Upgrade stops at preflight:** inspect `mfscli -SIC`, wait for replication, clear undergoal/missing chunks, and retry.

## License

GPL-3.0 — see [LICENSE](LICENSE).
