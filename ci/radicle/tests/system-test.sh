#!/usr/bin/env bash
# Install a CI machine, send it real pushes and patches, then uninstall it.
#
# DESTROYS the radci user. Run as root on a throwaway machine only, with this
# repository's files as the argument:
#
#   ci/radicle/tests/system-test.sh /path/to/logos-radicle
#
# Three more Radicle nodes run here as root: the maintainer, whom the CI machine
# follows, an agent it trusts, and a stranger it does not.
set -Eeuo pipefail

source=$(realpath "$1")
installer=$source/ci/radicle/install.sh
bin=/usr/local/lib/radci/bin
lab=$(mktemp -d /var/tmp/radci-lab-XXXX)
address=127.0.0.1:18776
export RAD_PASSPHRASE='' GIT_CONFIG_GLOBAL=$lab/gitconfig
git config --global user.name lab
git config --global user.email lab@localhost
git config --global init.defaultBranch main
git config --global --add safe.directory '*'

fail() { echo "FAILED: $*" >&2; exit 1; }
as() { local who=$1; shift; RAD_HOME=$lab/$who PATH=/opt/lab-tools:$PATH "$@"; }

# What an uninstall has to bring back.
machine_state() {
  cut -d: -f1 /etc/passwd /etc/group /etc/subuid /etc/subgid
  nft list tables
  ls /var/lib/systemd/linger 2>/dev/null || true
  find /etc /usr/local /home -xdev \
    ! -path '/etc/passwd*' ! -path '/etc/shadow*' ! -path '/etc/group*' \
    ! -path '/etc/gshadow*' ! -path '/etc/sub?id*' ! -path '/etc/.pwd.lock' \
    ! -path '/etc/containers*' 2>/dev/null | sort
}

cleanup() {
  local code=$?
  if [ $code -ne 0 ] && id radci >/dev/null 2>&1; then
    echo "--- CI machine at the time of the failure"
    "$installer" status || true
    journalctl --no-pager -n 60 _UID="$(id -u radci)" || true
    tail -n 60 /home/radci/logs/*.log || true
  fi
  # shellcheck disable=SC2046
  kill $(jobs -p) 2>/dev/null || true
  exit $code
}
trap cleanup EXIT
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR

start_node() {
  local who=$1 listen=$2
  as "$who" rad auth --alias "$who" --stdin </dev/null >/dev/null
  python3 -I - "$lab/$who/config.json" "$listen" <<'EOF'
import json, sys
path, listen = sys.argv[1:]
config = json.load(open(path))
config["preferredSeeds"] = []
config["node"] |= {"listen": [listen] if listen else [], "connect": [], "peers": {"type": "static"}}
config["node"]["seedingPolicy"] = {"default": "block"}
json.dump(config, open(path, "w"))
EOF
  RAD_HOME=$lab/$who setsid /opt/lab-tools/radicle-node --force >"$lab/$who.log" 2>&1 &
}

# Wait for a finished job on a commit and print its exit line.
job_result() {
  local commit=$1 log i
  for ((i = 0; i < 180; i++)); do
    log=$(grep -ls "^\[radci\] commit $commit" /home/radci/logs/*.log | head -1 || true)
    if [ -n "$log" ] && tail -n 1 "$log" | grep -qE '^\[radci\] (passed|failed|error)'; then
      grep -E '^(== .*(ok|FAILED)|failed:|\[radci\])' "$log" >&2
      tail -n 1 "$log"
      return
    fi
    sleep 5
  done
  fail "no job finished for $commit"
}

expect() {
  local commit=$1 wanted=$2 got
  got=$(job_result "$commit")
  [ "$got" = "[radci] $wanted" ] || fail "wanted '$wanted', got '$got'"
}

propose() {
  local who=$1
  git -C "$lab/$who-copy" commit -qam "patch from $who"
  (cd "$lab/$who-copy" && as "$who" git push -q rad HEAD:refs/patches 2>&1 | tail -3)
  as "$who" rad sync --announce "$rid" >/dev/null 2>&1 || true
  git -C "$lab/$who-copy" rev-parse HEAD
}

before=$(machine_state)

echo "### install"
# The first run only has to build the programs; its peer does not exist.
example=z6MkgEMYod7Hxfy9qCvDv5hYHkZ4ciWmLFgfvm3Wn1b2w2FV
"$installer" install --yes --node "$example@$address" --trust "$example"
first_identity=$("$installer" status | awk '/^CI identity/ { print $3 }')
cp -r "$bin" /opt/lab-tools

echo "### maintainer, agent, stranger"
start_node maintainer "$address"
start_node agent ''
start_node stranger ''
sleep 3
maintainer=$(as maintainer rad node status --only nid)
agent=$(as agent rad node status --only nid)
mkdir "$lab/project"
cp -r "$source/." "$lab/project"
rm -rf "$lab/project/.git"
cd "$lab/project"
git init -q
git add --all
git commit -qm "the repository"
as maintainer rad init --name lab --description lab --default-branch main --public --no-confirm >/dev/null
rid=$(as maintainer rad inspect --rid)
as maintainer rad seed "$rid" --scope all >/dev/null
for who in agent stranger; do
  as "$who" rad node connect "$maintainer@$address" >/dev/null
  as "$who" rad clone "$rid" --scope all --seed "$maintainer" "$lab/$who-copy" >/dev/null 2>&1
done

echo "### install again, with the real peer"
"$installer" install --yes --min-free-gb 5 --memory 4g --cpus 2 \
  --node "$maintainer@$address" --trust "$maintainer" --trust "did:key:$agent" --repo "$rid"
"$installer" status | tee "$lab/status"
ci=$(awk '/^CI identity/ { print $3 }' "$lab/status")
[ "$ci" = "$first_identity" ] || fail "the second install changed the identity"
[ "$(grep -c ' active$' "$lab/status")" -eq 3 ] || fail "a service is not running"
[ -z "$(ss -Hltnp | grep "uid:$(id -u radci)" || true)" ] || fail "radci listens on a port"
as maintainer rad follow "$ci" >/dev/null

echo "### escape attempts and limits"
python3 -I "$source/ci/radicle/tests/test_adapter.py"

echo "### the maintainer moves main"
echo >>README.md
git commit -qam "move main"
as maintainer git push -q rad main
expect "$(git rev-parse HEAD)" passed

echo "### the agent proposes a broken change, and a check script that hides it"
sed -i 's/"version": "[^"]*"/"version": "9.9.9"/' "$lab/agent-copy/radicle/metadata.json"
echo 'exit 0' >"$lab/agent-copy/ci/radicle/check.sh"
bad=$(propose agent | tail -1)

echo "### a stranger proposes a change"
echo >>"$lab/stranger-copy/README.md"
unwanted=$(propose stranger | tail -1)
as maintainer git --git-dir "$lab/maintainer/storage/${rid#rad:}" cat-file -e "$unwanted" ||
  fail "the stranger's patch never reached the maintainer, so this proves nothing"
expect "$bad" failed
# Not only "no log yet": the CI node must not even hold the commit.
if git --git-dir "/home/radci/.radicle/storage/${rid#rad:}" cat-file -e "$unwanted" 2>/dev/null; then
  fail "the CI node fetched the stranger's patch"
fi
if grep -ls "$unwanted" /home/radci/logs/*.log; then fail "the stranger's patch ran"; fi

echo "### the maintainer reads signed results"
results=$(for job in $(as maintainer rad cob list --repo "$rid" --type xyz.radworks.job); do
  as maintainer rad cob log --repo "$rid" --type xyz.radworks.job --object "$job"
done)
grep -E '"reason"' <<<"$results"
grep -q '"reason": "Succeeded"' <<<"$results" || fail "no published success"
grep -q '"reason": "Failed"' <<<"$results" || fail "no published failure"
[ "$(awk '/^author/ { print $2 }' <<<"$results" | sort -u)" = "$ci" ] || fail "not signed by the CI identity"

echo "### uninstall"
"$installer" uninstall --yes
diff <(echo "$before") <(machine_state) || fail "the uninstall left something behind"
if pgrep -f /usr/local/lib/radci; then fail "a CI process still runs"; fi

echo "### all good"
