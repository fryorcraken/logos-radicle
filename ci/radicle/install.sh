#!/usr/bin/env bash
# Set up, inspect or remove a Radicle CI machine. README.md explains the design.
#
#   sudo ./install.sh install --node NID@HOST:PORT --trust NID [--trust NID …]
#   sudo ./install.sh status
#   sudo ./install.sh uninstall
#
# Run `install` again with the same options to upgrade: it rebuilds the job
# image and keeps the CI identity. It installs no system packages.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
user=radci
home=/home/$user
etc=/etc/radci
lib=/usr/local/lib/radci
firewall_unit=/etc/systemd/system/radci-firewall.service

node='' trust=() yes=''
repo=rad:z39LLirsD1d4BvWMa9gFoi2B88413
memory=8g cpus=4 min_free_gb=20

usage() {
  cat <<EOF
install options:
  --node NID@HOST:PORT  the Radicle node to follow; the only peer this machine dials
  --trust NID           whose pushes and patches may start a job (repeatable)
  --repo RID            repository to test (default: $repo)
  --memory SIZE         memory limit of a job (default: $memory)
  --cpus N              processor limit of a job (default: $cpus)
  --min-free-gb N       stop a job when less disk space is left (default: $min_free_gb)
install and uninstall:
  --yes                 do not ask for confirmation
EOF
}

die() { echo "install.sh: $*" >&2; exit 1; }
say() { echo "==> $*"; }

confirm() {
  [ -n "$yes" ] && return
  read -r -p "Continue? [y/N] " answer
  [ "$answer" = y ] || die "nothing was changed"
}

uid() { id -u "$user"; }

# Run a command as the CI user, with none of root's environment.
as_ci() {
  local run
  run=/run/user/$(uid)
  runuser -u "$user" -- env -i -C "$home" HOME="$home" USER="$user" \
    PATH="$lib/bin:/usr/bin:/bin" RAD_PASSPHRASE='' XDG_RUNTIME_DIR="$run" \
    DBUS_SESSION_BUS_ADDRESS="unix:path=$run/bus" "$@"
}

# Unlike `rad node status`, this answers while the node is stopped.
ci_identity() { as_ci rad self --did | sed 's/^did:key://'; }

check_machine() {
  local missing=() tool
  for tool in podman git python3 nft newuidmap pasta loginctl; do
    command -v "$tool" >/dev/null || missing+=("$tool")
  done
  [ ${#missing[@]} -eq 0 ] || die "missing: ${missing[*]}
On Fedora: sudo dnf install podman passt git-core python3 nftables shadow-utils"
  [ -e /sys/fs/cgroup/cgroup.controllers ] || die "limits on jobs need cgroup v2"
  python3 -c 'import tomllib' || die "Python 3.11 or newer is needed"
  local git_version
  git_version=$(git --version | awk '{ print $3 }')
  printf '2.47\n%s\n' "$git_version" | sort -VC || die "Radicle needs git 2.47, this is $git_version"
}

check_options() {
  [[ $node =~ ^z6Mk[a-zA-Z0-9]+@.+:[0-9]+$ ]] || die "--node must be NID@HOST:PORT"
  [ ${#trust[@]} -gt 0 ] || die "--trust is needed at least once"
  local nid
  for nid in "${trust[@]}"; do
    [[ $nid =~ ^z6Mk[a-zA-Z0-9]+$ ]] || die "--trust must be a node id: $nid"
  done
  [[ $repo =~ ^rad:z[a-zA-Z0-9]+$ ]] || die "--repo must look like rad:z…"
  [[ $memory =~ ^[0-9]+[mg]$ ]] || die "--memory must look like 8g"
  [[ $cpus =~ ^[0-9]+$ && $min_free_gb =~ ^[0-9]+$ ]] || die "--cpus and --min-free-gb must be numbers"
}

create_user() {
  if id "$user" >/dev/null 2>&1; then
    [ -d "$etc" ] || die "a user named $user exists and is not from this script"
  else
    install -d "$etc"
    useradd --create-home --home-dir "$home" --shell /usr/sbin/nologin \
      --comment "Radicle CI jobs" "$user"
  fi
  chmod 700 "$home"
  grep -q "^$user:" /etc/subuid || die "$user has no range in /etc/subuid"
  # Its services run without anyone logging in.
  loginctl enable-linger "$user"
  local i
  for ((i = 0; i < 30; i++)); do
    [ -S "/run/user/$(uid)/bus" ] && return
    sleep 1
  done
  die "the service manager of $user did not start"
}

# One nft rule for each address of the followed node and each DNS server.
allowed_addresses() {
  local host port address family
  host=${node#*@} port=${node##*:}
  host=${host%:*} host=${host#[} host=${host%]}
  local peers servers
  peers=$(getent ahosts "$host" | awk '{ print $1 }' | sort -u)
  [ -n "$peers" ] || die "cannot resolve $host"
  servers=$(awk '$1 == "nameserver" { print $2 }' /etc/resolv.conf)
  for address in $peers; do
    [[ $address == *:* ]] && family=ip6 || family=ip
    echo "    $family daddr $address tcp dport $port accept"
  done
  for address in $servers; do
    [[ $address == *:* ]] && family=ip6 || family=ip
    echo "    $family daddr $address meta l4proto { tcp, udp } th dport 53 accept"
  done
}

load_firewall() {
  local ids rules text
  ids="$(uid), $(awk -F: -v u="$user" '$1 == u { print $2 "-" $2 + $3 - 1 }' /etc/subuid | paste -sd,)"
  rules=$(allowed_addresses)
  text=$(<"$here/firewall.nft")
  text=${text//@UIDS@/$ids}
  printf '%s\n' "${text//@ALLOW@/$rules}" >"$etc/firewall.nft"
  install -m 644 "$here/systemd/radci-firewall.service" "$firewall_unit"
  systemctl daemon-reload
  systemctl enable --quiet radci-firewall.service
  systemctl restart radci-firewall.service
}

install_tools() {
  local wanted
  wanted=$(sha256sum <"$here/tools.Containerfile")
  if [ "$(cat "$lib/tools.sha256" 2>/dev/null)" = "$wanted" ]; then return; fi
  as_ci podman build --pull=newer --tag localhost/radci-tools - <"$here/tools.Containerfile"
  install -d "$lib/bin"
  as_ci podman run --rm --network none localhost/radci-tools tar -c -C /out/bin . |
    tar -x -C "$lib/bin" --no-same-owner
  as_ci podman image prune --all --force >/dev/null
  echo "$wanted" >"$lib/tools.sha256"
}

write_config() {
  cat >"$etc/job.toml" <<EOF
# Read by adapter.py. Written by install.sh.
repository = "$repo"
image = "localhost/radci-job"
log_dir = "$home/logs"
keep_logs = 200
max_log_mb = 20
memory = "$memory"
cpus = $cpus
pids = 2048
timeout_minutes = 60
min_free_gb = $min_free_gb
EOF
  {
    cat <<EOF
# Which events start a job. Written by install.sh.
db: $home/ci.db
report_dir: $home/reports
max_run_time: 75min
queue_len_interval: 1h
concurrent_adapters: 1
update_job_cobs: true
adapters:
  podman:
    command: $lib/adapter.py
    env: {}
    sensitive_env: {}
triggers:
  - adapter: podman
    filters:
    - !And
      - !Repository "$repo"
      - !Or
EOF
    printf '        - !Node "%s"\n' "${trust[@]}"
    cat <<EOF
      - !Or
        - !DefaultBranch
        - !PatchCreated
        - !PatchUpdated
EOF
  } >"$etc/cib.yaml"
}

# The node listens nowhere, dials one peer and takes one repository, from the
# trusted identities and the repository's delegates only.
set_up_node() {
  as_ci test -d "$home/.radicle/keys" || as_ci rad auth --alias radci --stdin </dev/null
  as_ci python3 -I - "$node" <<'EOF'
import json, pathlib, sys
path = pathlib.Path.home() / ".radicle/config.json"
config = json.loads(path.read_text())
config["preferredSeeds"] = []
config["node"] |= {
    "listen": [],
    "externalAddresses": [],
    "connect": [sys.argv[1]],
    "peers": {"type": "static"},
    "seedingPolicy": {"default": "block"},
}
path.write_text(json.dumps(config, indent=2) + "\n")
EOF
  local nid
  for nid in "${trust[@]}"; do as_ci rad follow "$nid"; done
  as_ci rad seed "$repo" --scope followed --no-fetch
  as_ci mkdir -p "$home/logs" "$home/reports" "$home/.config/systemd/user"
}

start_services() {
  local unit
  for unit in radci-node radci-broker; do
    as_ci tee "$home/.config/systemd/user/$unit.service" \
      <"$here/systemd/$unit.service" >/dev/null
  done
  as_ci systemctl --user daemon-reload
  as_ci systemctl --user enable --quiet radci-node radci-broker
  as_ci systemctl --user restart radci-node radci-broker
}

wait_for_repository() {
  local end=$((SECONDS + 60))
  while [ $SECONDS -lt $end ]; do
    [ -d "$home/.radicle/storage/${repo#rad:}" ] && return
    as_ci rad sync --fetch --timeout 10 "$repo" >/dev/null 2>&1 || true
    sleep 2
  done
  echo "The repository has not arrived from $node yet. Check: sudo $0 status" >&2
}

do_install() {
  check_options
  check_machine
  cat <<EOF
This will, on this machine:
  - create the user $user with its own Radicle identity, in $home
  - add a firewall table that only affects that user: public internet, DNS and
    ${node#*@}, but not this machine or your home network
  - put programs in $lib and settings in $etc
  - run a Radicle node and a CI broker as $user. Nothing listens for connections.
A job starts for ${repo} when one of these pushes to it:
$(printf '  %s\n' "${trust[@]}")
Undo all of it with: sudo $0 uninstall
EOF
  confirm
  umask 022
  say "user and firewall"
  create_user
  as_ci systemctl --user stop radci-broker 2>/dev/null || true
  load_firewall
  say "Radicle programs (the first build takes about 15 minutes)"
  install_tools
  say "job image"
  as_ci podman build --pull=newer --no-cache --tag localhost/radci-job - <"$here/job.Containerfile"
  as_ci podman image prune --force >/dev/null
  say "settings and services"
  install -m 755 "$here/adapter.py" "$lib/adapter.py"
  write_config
  set_up_node
  start_services
  wait_for_repository
  cat <<EOF

Installed. This CI identity is: $(ci_identity)
On your own node, accept its results with:
  rad follow $(ci_identity) --alias radci
EOF
}

do_status() {
  id "$user" >/dev/null 2>&1 || die "not installed"
  echo "CI identity:  $(ci_identity)"
  echo "firewall:     $(systemctl is-active radci-firewall || true)"
  echo "node:         $(as_ci systemctl --user is-active radci-node || true)"
  echo "broker:       $(as_ci systemctl --user is-active radci-broker || true)"
  echo "latest jobs, newest first, in $home/logs:"
  local log
  as_ci find "$home/logs" -name '*.log' -printf '%T@ %TF %.5TT %p\n' | sort -rn | head -5 |
    while read -r _ day time log; do
      echo "  $day $time $(tail -n 1 "$log" | cut -c 1-80)  $(basename "$log")"
    done
}

do_uninstall() {
  cat <<EOF
This will remove the user $user with everything in $home (its Radicle identity,
job logs, images and caches), its firewall table, $lib and $etc.
Results it already published stay in the repository.
EOF
  confirm
  if id "$user" >/dev/null 2>&1; then
    [ -d "$etc" ] || die "a user named $user exists and is not from this script"
    say "services"
    as_ci systemctl --user stop radci-broker radci-node 2>/dev/null || true
    loginctl disable-linger "$user"
    systemctl stop "user@$(uid).service" 2>/dev/null || true
    pkill -KILL -u "$user" || true
    say "user, identity, logs, images"
    userdel --remove "$user"
  fi
  say "firewall and files"
  systemctl disable --quiet --now radci-firewall.service 2>/dev/null || true
  rm -rf "$firewall_unit" "$lib" "$etc"
  systemctl daemon-reload
  echo "Uninstalled. On your own node: rad unfollow the CI identity."
}

command=${1:-}
[ $# -gt 0 ] && shift
while [ $# -gt 0 ]; do
  case $1 in
    --yes) yes=1; shift; continue ;;
    --node | --trust | --repo | --memory | --cpus | --min-free-gb)
      [ $# -ge 2 ] || die "$1 needs a value" ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  case $1 in
    --node) node=$2 ;;
    --trust) trust+=("${2#did:key:}") ;;
    --repo) repo=$2 ;;
    --memory) memory=$2 ;;
    --cpus) cpus=$2 ;;
    --min-free-gb) min_free_gb=$2 ;;
  esac
  shift 2
done

case $command in
  install | status | uninstall)
    [ "$(id -u)" -eq 0 ] || die "run this with sudo"
    "do_$command" ;;
  *) sed -n '2,/^set /p' "${BASH_SOURCE[0]}" | sed -n 's/^# \{0,1\}//p'; usage ;;
esac
