# Proposal

## Why

Scaffold supports one Basecamp release at a time. v0.6.0 moved from 0.3.0 to
0.4.2, so this repo was on a stack scaffold no longer describes, and its tests
ran against a Basecamp older than the one users install.

## What Changes

These move as one set:

- `LGS_VERSION` 0.5.0 → 0.6.0 in both workflows.
- `scaffold.toml` to schema 0.3.0, with the Basecamp (0.4.2), `lgpm`, LEZ and
  SPEL pins scaffold 0.6.0 defaults to.
- `logos-module-builder` 0.3.0 → 0.4.0 in both `flake.nix` files, and the
  relocked `radicle/flake.lock`.
- The logos cache's public key in `ui-tests.yml`, which upstream rotated.

Basecamp 0.4 broke the e2e layer in two places, both fixed here:

- It refuses an app whose files do not match its manifest, so the modules are
  installed with `lgpm` before sitometres runs them.
- It no longer logs backend calls by default, so the runs turn that log on.

No module source changes. sitometres stays at 0.2.0, the latest release.

## Capabilities

None. This is a toolchain change, so it declares `skip_specs: true`.

## Impact

- A package built from here comes from module-builder 0.4.0. Whether an older
  Basecamp loads it was not tested.
- A local checkout needs `lgs` 0.6.0, and `lgs basecamp setup` again before
  `install` or `launch`.
