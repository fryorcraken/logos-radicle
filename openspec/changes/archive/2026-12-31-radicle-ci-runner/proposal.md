# Proposal

## Why

Every check of this repository runs on GitHub. A patch on Radicle has no result
to read before it is merged, so Radicle cannot replace a pull request yet.

## What Changes

- `ci/radicle/`: an adapter for the Radicle CI broker that runs jobs in rootless
  podman, the job image and scripts, and an installer that can also uninstall.
- A workflow that tests all of it on a throwaway Fedora.
- The lint steps written inside `ci.yml` move to `.github/scripts/`, so that both
  runners call the same files.

## Capabilities

None. Neither module changes, so it declares `skip_specs: true`.

## Impact

- Nothing runs until the owner installs it on a machine.
- The Nix builds and the end-to-end specs stay on GitHub only.
