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

# Install MooseFS 4.59.2 master
RUN apt-get update && apt-get install -y --no-install-recommends \
    moosefs-master=${MOOSEFS_VERSION} \
    && rm -rf /var/lib/apt/lists/*

# Default FILE_UMASK=027 makes ACL-masked files read-only for the SFTP/FTP user.
# 002 keeps group/shared files writable (MFS_MASTER_CONFIG can still override).
RUN printf 'FILE_UMASK = 002\n' > /etc/mfs/mfsmaster.cfg

EXPOSE 9419 9420 9421

# Quoted heredoc prevents Docker from expanding $MFS_ENV / $MFS_MASTER_CONFIG at build time
RUN cat <<'EOF' > /usr/sbin/master.sh
#!/usr/bin/env bash

# Set default MooseFS environment to PRODUCTION
MFS_ENV="${MFS_ENV:-PROD}"

# Set correct owner
chown -R mfs:mfs /var/lib/mfs

# Overwrite mfsmaster.cfg if passed in
# This will base64 decode MFS_MASTER_CONFIG variable text
# Substitute any env variables in decoded text
# Save text into /etc/mfs/mfsmaster.cfg
if [ ! -z ${MFS_MASTER_CONFIG+X} ];
    then
        echo "$MFS_MASTER_CONFIG" | base64 -d | envsubst > /etc/mfs/mfsmaster.cfg
fi

# We have to be sure that we have metadata files
if [ -f /var/lib/mfs/metadata.mfs ];
then
    exec mfsmaster -f
else
    if [[ -f /var/lib/mfs/metadata.mfs.back.1 && -f /var/lib/mfs/changelog.0.mfs ]];
    then
        echo "Can't find metadata.mfs file"
        echo "Let's try to restore it"
        exec mfsmaster -a -f
    else
        if [  "$MFS_ENV" == "TEST" ];
        then
            echo "MFSM NEW" > /var/lib/mfs/metadata.mfs
            exec mfsmaster -f
        else

            if [[ -f /var/lib/mfs/metadata.mfs.back ]];
            then
                echo "renaming metadata.mfs.back to metadata.mfs"
                mv /var/lib/mfs/metadata.mfs.back /var/lib/mfs/metadata.mfs
                exec mfsmaster -f
            else
                echo "No /var/lib/mfs/metadata.mfs file!"
                echo "creating a new one..."
                echo "MFSM NEW" > /var/lib/mfs/metadata.mfs
                exec mfsmaster -a -f
            fi
        fi
    fi
fi
EOF

RUN chmod 700 /usr/sbin/master.sh && \
    chown root:root /usr/sbin/master.sh

CMD ["master.sh"]
