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
    && rm -rf /var/lib/apt/lists/*

# Add MooseFS GPG key and repository (MooseFS 4)
RUN install -d -m 0755 /etc/apt/keyrings \
    && wget -qO - https://repository.moosefs.com/moosefs.key | \
    gpg --dearmor -o /etc/apt/keyrings/moosefs.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/moosefs.gpg] http://repository.moosefs.com/moosefs-4/apt/debian/$(lsb_release -sc) $(lsb_release -sc) main" > /etc/apt/sources.list.d/moosefs.list

# Install MooseFS 4.59.2 GUI (C-based) and CLI
RUN apt-get update && apt-get install -y --no-install-recommends \
    moosefs-gui=${MOOSEFS_VERSION} \
    moosefs-cli=${MOOSEFS_VERSION} \
    && rm -rf /var/lib/apt/lists/*

EXPOSE 9425

# -f: run in foreground, "start": action to perform
CMD ["/usr/sbin/mfsgui", "-f", "start"]
