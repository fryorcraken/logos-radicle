# Design

## Decisions

### 1. The versions are scaffold 0.6.0's, not the newest of each

The rule and its reasons are Decision 1 of the archived `scaffold-0-5` design.
This time the two agree: scaffold 0.6.0's Basecamp (0.4.2) and module-builder
(0.4.0) are also the latest releases.

### 2. `lgpm` installs the modules the specs run

Basecamp 0.4 hashes an installed app and compares it with the app's manifest
before loading it. sitometres 0.2.0 unpacks a `.lgx` without its root `assets/`
directory, so every spec timed out at `open`, with "its files were modified or
damaged since it was installed" in Basecamp's log.

`stage-e2e-modules.sh` installs both packages with the pinned `lgpm`, and
sitometres copies that tree unchanged. The same modules then pass every spec.

Rejected: a patched or forked sitometres. This repo was pinned to a fork of it
once and spent effort getting off it. The script can go when a sitometres
release unpacks `assets/`.

### 3. Call logging is turned on, not the assertion dropped

`logos-protocol` put its per-call messages behind the `logos.protocol.calls`
logging category, off by default. `sync.yaml` asserts that a poll reached the
module, and failed with "no backend calls at all" while the poll plainly
worked. Setting `QT_LOGGING_RULES` restores the evidence.

### 4. The rotated cache key is replaced, and the `ci` cache is not trusted

Upstream's Basecamp flake names a new key for `cache.nix.logos.co/public`. With
the old key Nix refuses those packages and compiles all of them. With the new
one, only Basecamp itself is missing from that cache.

`cache.nix.logos.co/ci` does have Basecamp 0.4.2. It stays out, because it holds
what upstream's CI built rather than what upstream released. The cost is one
Basecamp compile on each cold run.

### 5. The Wayland instructions are removed

Scaffold 0.6.0 makes a relative `WAYLAND_DISPLAY` absolute at launch, so the
shell-profile line this repo asked for has no job. This was read from
scaffold's source and tests. No launch on a Wayland desktop was made.

## Risks

- **Quitting now reaches the module.** Basecamp 0.3.0 killed a module on quit
  with SIGKILL. Traced on 0.4.2, the module gets SIGTERM.
