# The image every job runs in. Ubuntu 24.04 because GitHub's runners use it,
# so a check gives the same answer in both places.
FROM docker.io/library/ubuntu:24.04

RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends \
      bash ca-certificates curl gcc g++ git python3 xz-utils \
      pkg-config libssl-dev zlib1g-dev \
      qt6-base-dev qt6-declarative-dev qt6-declarative-dev-tools \
      qml6-module-qtquick qml6-module-qtquick-controls \
      qml6-module-qtquick-layouts qml6-module-qtquick-templates \
      qml6-module-qtquick-window qml6-module-qttest \
      qml6-module-qtqml-workerscript libgl1-mesa-dev \
 && rm -rf /var/lib/apt/lists/*

COPY --from=docker.io/library/node:24-bookworm-slim /usr/local/bin/node /usr/local/bin/node
COPY --from=docker.io/library/node:24-bookworm-slim /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/npm
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm

# Current stable, as in ci.yml. The image only moves when it is rebuilt.
ENV RUSTUP_HOME=/opt/rustup PATH=/opt/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
RUN curl --proto '=https' -sSfo /tmp/rustup-init \
      "https://static.rust-lang.org/rustup/dist/$(uname -m)-unknown-linux-gnu/rustup-init" \
 && chmod +x /tmp/rustup-init \
 && CARGO_HOME=/opt/cargo /tmp/rustup-init -y -q --no-modify-path \
      --profile minimal --component rustfmt,clippy \
 && rm /tmp/rustup-init

# Jobs run as user 1000. podman gives a new volume the owner of the directory
# it is mounted on.
RUN install -d -o 1000 -g 1000 /work /cache
