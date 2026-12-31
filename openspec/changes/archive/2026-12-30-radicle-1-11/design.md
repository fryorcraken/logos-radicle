# Design

## Decisions

### 1. Radicle 1.11's crates, not 1.12's

`radicle` 0.27 (Radicle 1.12) was published on the day of this change. It needs
rustc 1.92, and `nixpkgs-fetch` provides 1.91.1. The fixes this change is for
are all in 1.11. Moving the compiler and the library together would make a
failure in either hard to place.

### 2. Eight crates are held at their 1.11 patch release

The 1.12 release also published patches such as `radicle-core` 0.5.1. They
satisfy 0.26's requirements, so `cargo update` selects them, and they need rustc
1.92 too. `cargo test` passed with them and the Nix build refused them. The
lockfile now holds the versions published with 1.11. `docs/rust-ffi.md` says how
to update without undoing this.

### 3. The tests attack a repository rather than check a version

A version assertion would pass if the module stopped using the crate's
evaluation. The tests write the hostile commits with plain Git, under a
stranger's namespace, and assert on what `get_issue` returns.

They cover changes signed by 1.11. Changes signed by older versions follow a
separate rule in the crate, which has its own tests there.

## Risks

- **The Git requirement is not surfaced.** The setup screen reports the Git
  version it found and accepts any. A minimum there would be a change to the
  `embedded-setup` spec, so it is left out of this one.
