#!/bin/sh
# Shared setup for the e2e wrapper scripts, sourced by run-local-e2e.sh and
# run-write-e2e.sh.
#
# WHY THIS FILE EXISTS: those two scripts differ only in which profile they
# point the run at — local uses your own, write seeds a throwaway one. Every
# other value is the same, and keeping two copies in step by hand failed
# twice. The second time, `run-write-e2e.sh` was left naming
# `lgs basecamp setup --inspector` after that flag had been dropped everywhere
# else, so following its own error message got you an unrecognised-flag error.
# Neither script runs in CI, so nothing caught it either time.
#
# Sourced, not executed: it sets variables the caller uses. The caller is
# expected to have run `set -eu` and to have defined:
#   root  - the repository root
#   label - a short name for messages, e.g. "local e2e"

# The same version as ui-tests.yml's SITOMETRES; ci.yml's lint fails when the
# two disagree (.github/scripts/check-stack-pins.py).
#
# A published release. This was pinned to a fork commit for the inspector-probe
# bug, which only ever affected the BUNDLE: the released probe looks for
# `bin/.LogosBasecamp`, and a nix dirBundler bundle ships
# `bin/.LogosBasecamp.elf`. The dev `#app` these scripts use ships the former,
# so a published version works again.
#
# See the note on SITOMETRES in ui-tests.yml for why it is not an older one.
SITOMETRES="@paradoxcomputer/sitometres@0.2.0"

# The dev Basecamp — the QML inspector is ON in `#app` and off in the shipping
# bundles; see docs/e2e.md. Built to a local out-link rather than through
# `lgs basecamp setup`, which would also seed profiles and rewrite
# scaffold.toml.
basecamp_bin="$root/result-basecamp/bin/LogosBasecamp"
if [ ! -x "$basecamp_bin" ]; then
    echo "$label: no Basecamp at $basecamp_bin" >&2
    echo "        Build it first — the expensive one-time step:" >&2
    echo "          nix build \"github:logos-co/logos-basecamp/\$(tomlq -r '.repos.basecamp.pin' scaffold.toml)#app\" \\" >&2
    echo "            -o result-basecamp --accept-flake-config" >&2
    echo "        Evaluation takes several GB; if that runs out of memory," >&2
    echo "        docs/e2e.md step 1 gives the two-process form." >&2
    exit 1
fi

# The DEV modules, matching the dev Basecamp. Mismatching the two halves gets
# you a UI that opens to nothing and a timeout on step 1 — see docs/e2e.md.
sh "$here/stage-e2e-modules.sh"
app_dir="$root/.scaffold/basecamp/e2e-installed"

# Makes Basecamp log each backend call, which `calls:` assertions read. Off by
# default since 0.4; sitometres adds its own rule in front of this one.
call_tracing="QT_LOGGING_RULES=logos.protocol.calls.debug=true"

# No --variant is passed by either caller: sitometres' hostVariant() default is
# `linux-amd64-dev`, which is exactly what `.#lgx` produces. Passing
# `--variant linux-amd64` here would BREAK the run rather than fix it — that
# flag belonged to the portable bundle.
