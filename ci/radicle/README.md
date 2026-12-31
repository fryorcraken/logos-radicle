# Radicle CI on your own machine

Runs this repository's fast checks on each push to `main` and each patch, and
publishes a signed pass or fail on Radicle. Every job runs in rootless podman
containers, under a Linux user of its own.

## Install

You need Fedora and about 30 GB of free disk space:

```
sudo dnf install podman passt git-core python3 nftables shadow-utils
sudo ci/radicle/install.sh install \
  --node <node ID>@<host>:<port> \
  --trust <your node ID> --trust <your agents' node ID>
```

- `--node` is your own Radicle node, the only peer this machine dials. On the
  same machine, use `127.0.0.1` and the port in `rad config get node.listen`.
  That node must listen on the address. It can be loopback only.
- `--trust` names who can start a job. `rad node status --only nid` prints an ID.

The script lists its changes and asks before it makes them. The first run
compiles Radicle, which takes about 15 minutes. At the end it prints a
`rad follow` command. Run it on your own node, so that the node accepts results.

| To | Run |
|---|---|
| see the services and the latest jobs | `sudo ci/radicle/install.sh status` |
| read a job's log | `sudo less /home/radci/logs/<file>` |
| upgrade, or refresh the job image | the `install` command again |
| remove everything | `sudo ci/radicle/install.sh uninstall` |

`uninstall` deletes the `radci` user with its identity, logs, images and caches,
the firewall table and the installed files. It leaves the dnf packages and any
results already published.

**The checks start once `fetch.sh` and `check.sh` are on `main`.** Until then,
each job stops with an error that says so.

A push or patch that arrives while the broker is stopped gets no job. Push again
to start one.

## What a job can and cannot reach

| | |
|---|---|
| Your files, keys and backups | Not visible. A job gets no host directory. An escape from the container would land in an unprivileged user that cannot open your home. |
| Files outside your home that every user can read | Not visible to a job, but readable by the `radci` user, like any other user. Check the permissions of a backup disk. |
| Your home network and this machine's own services | Blocked by a firewall rule for the `radci` user, and jobs refuse to run without it. |
| The internet | Only while `fetch.sh` downloads dependencies. The checks run with no network. |
| Incoming connections | None. The node and the broker only dial out. |
| Memory, processors, processes, time | Limited, with the numbers in `/etc/radci/job.toml`. |
| Disk | A job stops when less than `min_free_gb` is left. |
| The CI identity's key | Not visible. It can sign results and nothing else: it is no delegate. |

A patch cannot change how it is checked: `fetch.sh`, `check.sh` and the limits
come from `main` or from this machine. It can still change the tests, so a green
result says the patch passes *its own* tests. Read the diff of any test.

Patches and `main` use separate build caches, so a patch cannot plant something
that a later `main` run would use.

## How it fits together

```
your node  <--dials--  radci's node  -->  cib  -->  adapter.py  -->  podman
                          ^                              |
                          +---- signed result <----------+
```

| File | Role |
|---|---|
| `adapter.py` | runs one job: unpack, `fetch.sh`, `check.sh`, each in a new container |
| `fetch.sh`, `check.sh` | what a job does, always read from `main` |
| `job.Containerfile` | the image jobs run in |
| `tools.Containerfile` | builds `rad`, `radicle-node` and `cib` |
| `firewall.nft`, `systemd/` | installed by `install.sh` |

`tests/system-test.sh` does all of the above on a throwaway Fedora: install, a
push, a bad patch, a stranger's patch, escape attempts and uninstall.
`.github/workflows/radicle-ci.yml` runs it when a file here changes.
