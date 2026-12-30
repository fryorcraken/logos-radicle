#!/bin/sh
# Install both dev packages the way a user's Basecamp gets them, for the e2e
# layer to run. No arguments. Run by ui-tests.yml and by e2e-env.sh.
#
# WHY NOT HAND SITOMETRES THE .lgx FILES: since 0.4 Basecamp re-hashes an
# installed app against its manifest before loading it. sitometres 0.2.0
# unpacks a .lgx itself and leaves out the package's root `assets/`, so
# Basecamp answers "Refusing to load radicle_ui - its files were modified or
# damaged since it was installed" and every spec times out at `open`. `lgpm`
# writes the tree Basecamp expects, and sitometres copies an installed tree
# unchanged. See docs/e2e.md, "Why the modules are installed with lgpm first".
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)

lgpm="$root/result-lgpm/bin/lgpm"
packages="$root/.scaffold/basecamp/lgx"
installed="$root/.scaffold/basecamp/e2e-installed"

if [ ! -x "$lgpm" ]; then
    echo "stage e2e modules: no lgpm at $lgpm" >&2
    echo "        Build the one scaffold.toml pins (docs/e2e.md step 1):" >&2
    echo "          nix build \"github:logos-co/logos-package-manager/\$(tomlq -r '.repos.lgpm.pin' scaffold.toml)#cli\" -o result-lgpm" >&2
    exit 1
fi
if [ ! -d "$packages" ]; then
    echo "stage e2e modules: no dev build at $packages" >&2
    echo "        Run \`lgs basecamp build --variant lgx\` first." >&2
    exit 1
fi

# Rebuilt every time, so a run never tests the previous build's modules.
rm -rf "$installed"
mkdir -p "$installed/modules" "$installed/plugins"
"$lgpm" --modules-dir "$installed/modules" --ui-plugins-dir "$installed/plugins" \
    --allow-unsigned install --dir "$packages"

# lgpm's exit code does not say which packages it found, so name both.
for dir in modules/radicle plugins/radicle_ui; do
    [ -f "$installed/$dir/manifest.json" ] || {
        echo "stage e2e modules: lgpm installed nothing at $installed/$dir" >&2
        exit 1
    }
done
