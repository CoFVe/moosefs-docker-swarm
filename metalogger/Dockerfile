FROM debian:bookworm-slim

ARG DEBIAN_FRONTEND=noninteractive
ARG MOOSEFS_VERSION=4.59.2-1

# Install prerequisites
# lsb-release is needed to dynamically fetch the codename (e.g., "bookworm")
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

# Install MooseFS 4.59.2 metalogger
RUN apt-get update && apt-get install -y --no-install-recommends \
    moosefs-metalogger=${MOOSEFS_VERSION} \
    && rm -rf /var/lib/apt/lists/*

# Keep group/shared metadata files writable for the SFTP/FTP user
RUN printf 'FILE_UMASK = 002\n' > /etc/mfs/mfsmetalogger.cfg

# Create the startup script inside the image (no external .sh file needed)
RUN cat <<'EOF' > /usr/local/bin/entrypoint.sh
#!/usr/bin/env bash
set -e

# Set default MooseFS environment to PRODUCTION
export MFS_ENV="${MFS_ENV:-PROD}"

# Set correct owner
chown -R mfs:mfs /var/lib/mfs

# Overwrite mfsmetalogger.cfg if passed in
if [ ! -z "${MFS_METALOGGER_CONFIG+X}" ]; then
    echo "$MFS_METALOGGER_CONFIG" | base64 -d | envsubst > /etc/mfs/mfsmetalogger.cfg
fi

exec mfsmetalogger -f
EOF
RUN chmod 700 /usr/local/bin/entrypoint.sh

CMD ["/usr/local/bin/entrypoint.sh"]
