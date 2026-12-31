#!/usr/bin/env bash
# Download what check.sh needs. The only step of a job that has a network.
#
# The adapter runs this from the default branch, with the commit under test in
# /work/src. Run nothing from that commit here: read its lock files, no more.
set -euo pipefail

src=/work/src

# From /work, so that a .cargo/config.toml or rust-toolchain.toml in the commit
# is not picked up: cargo and rustup look for those from the current directory.
cd /work
export CARGO_HOME=/cache/cargo
cargo fetch --locked --manifest-path "$src/radicle/rust-ffi/Cargo.toml"

# ci.yml holds the one copy of this version.
version=$(sed -nE 's/.*@fission-ai\/openspec@([0-9.]+) .*/\1/p' "$src/.github/workflows/ci.yml")
npm install --silent --ignore-scripts --cache /cache/npm --prefix /work/openspec \
  "@fission-ai/openspec@$version"
