# Proposal

## Why

Radicle 1.11 fixed flaws that let anyone change someone else's issue or patch.
This module linked `radicle` 0.25.1, from before that release. A stranger could
close an issue again by replaying an old change, or act as a delegate by citing
an identity document they had forged. The module then showed the issue as
closed.

## What Changes

- `radicle` 0.25.1 → 0.26.0 and `radicle-node` 0.21.1 → 0.22.0, the crates of
  Radicle 1.11, with `git2` 0.21 → 0.22 to match.
- `tests/cob_security.rs` makes both attacks against a real repository and reads
  the issue back through the module. Both tests fail on 0.25.1.
- The vendor hash in `radicle/flake.nix`, and the crate line numbers cited in
  comments and `docs/rust-ffi.md`.

No source in `rust-ffi/src/` changes behaviour.

## Capabilities

None. This is a dependency change, so it declares `skip_specs: true`.

## Impact

- Comments and issues written from the app carry Radicle's second signature.
  Older clients still read them.
- An embedded node rebuilds its issue and patch cache the first time it starts.
- Radicle now asks for Git 2.47. Only the `radicle-node` binary enforces that,
  so the embedded node still starts on an older Git and says nothing about it.
