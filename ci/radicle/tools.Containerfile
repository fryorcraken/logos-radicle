# Builds the Radicle programs the CI machine runs, so that it needs no Rust
# toolchain. Debian 12's older C library lets the result run on any Fedora.
FROM docker.io/library/rust:1-bookworm

# --locked builds the dependency versions that each release was published with.
RUN cargo install --locked --root /out radicle-node@0.23.0 \
 && cargo install --locked --root /out radicle-cli@0.25.0 \
 && cargo install --locked --root /out radicle-remote-helper@0.18.3 \
 && cargo install --locked --root /out radicle-ci-broker@0.32.1 --bin cib --bin cibtool
