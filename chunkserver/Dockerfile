FROM debian:bookworm-slim

ARG DEBIAN_FRONTEND=noninteractive
ARG MOOSEFS_VERSION=4.59.2-1

# Install prerequisites
RUN apt-get update && apt-get install -y --no-install-recommends \
    wget \
    gnupg2 \
    lsb-release \
    ca-certificates \
    gettext-base \
    && rm -rf /var/lib/apt/lists/*

# Add MooseFS GPG key and repository (MooseFS 4)
RUN install -d -m 0755 /etc/apt/keyrings \
    && wget -qO - https://repository.moosefs.com/moosefs.key | \
    gpg --dearmor -o /etc/apt/keyrings/moosefs.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/moosefs.gpg] http://repository.moosefs.com/moosefs-4/apt/debian/$(lsb_release -sc) $(lsb_release -sc) main" > /etc/apt/sources.list.d/moosefs.list

# Install MooseFS 4.59.2 chunkserver
RUN apt-get update && apt-get install -y --no-install-recommends \
    moosefs-chunkserver=${MOOSEFS_VERSION} \
    && rm -rf /var/lib/apt/lists/*

# Keep group/shared chunk metadata and disk files writable for the SFTP/FTP user
RUN printf 'FILE_UMASK = 002\n' > /etc/mfs/mfschunkserver.cfg

EXPOSE 9422

# Prepare mount points and ownership before starting in foreground.
# 'set -e' makes the container fail fast on mkdir/chown errors (e.g. disk errors).
RUN cat <<'EOF' > /usr/local/bin/entrypoint.sh
#!/usr/bin/env bash
set -e
mkdir -p /mnt/hdd{0..7}/mfs
chown -R mfs:mfs /mnt/hdd{0..7} /var/lib/mfs
exec mfschunkserver -f
EOF
RUN chmod 700 /usr/local/bin/entrypoint.sh

CMD ["/usr/local/bin/entrypoint.sh"]
