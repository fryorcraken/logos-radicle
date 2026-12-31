#!/usr/bin/env -S python3 -I
"""Radicle CI adapter that runs each job in throwaway rootless podman containers.

The CI broker (`cib`) starts this once per job, writes one JSON trigger to
stdin and reads two JSON lines back. README.md describes what a job can reach.

A job is three containers that share one volume and never run together:

    unpack   no network   writes the commit's files into /work/src
    fetch    internet     ci/radicle/fetch.sh, downloads dependencies
    check    no network   ci/radicle/check.sh, its exit code is the result

Both scripts are read from the repository's default branch, never from the
commit under test. Exit codes: 0 passed, 1 failed, 2 the job could not be run.
"""

import errno
import fcntl
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
import tomllib
import uuid
from pathlib import Path

LABEL = "radci-job"
FETCH_SCRIPT = "ci/radicle/fetch.sh"
CHECK_SCRIPT = "ci/radicle/check.sh"

# git speaks to git here: a pack of one tree, so no history and no filters. An
# archive would obey `export-ignore`, which lets a commit hide files from CI.
UNPACK = """
git init -q /work/src && cd /work/src
git index-pack --stdin >/dev/null
git read-tree "$1"
git checkout-index --all
"""

# Everything but tab and newline: a job's output must not drive the terminal
# of whoever reads the log.
CONTROL_BYTES = bytes(b for b in range(32) if b not in b"\t\n") + b"\x7f"


class JobError(Exception):
    """The job could not be run, which says nothing about the commit."""


class Log:
    """The job's log file, cut off at a size limit."""

    def __init__(self, path, limit):
        self.file = open(path, "xb")
        self.left = limit

    def write(self, data):
        if self.left <= 0:
            return
        self.left -= len(data)
        self.file.write(data.translate(None, CONTROL_BYTES))
        if self.left <= 0:
            self.file.write(b"\n[log cut off: size limit reached]\n")
        self.file.flush()

    def note(self, text):
        self.file.write(f"[radci] {text}\n".encode())
        self.file.flush()


class Job:
    def __init__(self, config, run_id, log):
        self.config = config
        self.name = f"radci-{run_id}"
        self.log = log
        self.deadline = time.monotonic() + config["timeout_minutes"] * 60

    def run(self, lane, tree, repo, fetch, check):
        """Run the three containers. Returns whether the check passed."""
        podman("volume", "create", "--label", LABEL, self.name)
        pack = subprocess.Popen(
            [*repo, "pack-objects", "--revs", "--stdout", "-q"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
        )
        pack.stdin.write(f"{tree}\n".encode())
        pack.stdin.close()
        unpacked = self.container("unpack", lane, "none", UNPACK, tree, stdin=pack.stdout)
        pack.stdout.close()
        if pack.wait() != 0 or not unpacked:
            raise JobError("could not unpack the commit")
        # Not a verdict on the commit: the usual cause is a registry or this
        # machine's connection.
        if not self.container("fetch", lane, "pasta", fetch):
            raise JobError("could not fetch dependencies")
        return self.container("check", lane, "none", check)

    def container(self, step, lane, network, script, *args, stdin=subprocess.DEVNULL):
        c = self.config
        left = self.deadline - time.monotonic()
        self.log.note(f"{step}: starting, network {network}")
        process = subprocess.Popen(
            [
                "podman", "run", "--rm", "--interactive",
                "--name", self.name, "--label", LABEL,
                "--pull", "never", "--log-driver", "none",
                "--network", network, "--http-proxy=false",
                "--user", "1000:1000", "--cap-drop", "all",
                "--security-opt", "no-new-privileges",
                "--read-only", "--tmpfs", "/tmp:rw,exec,mode=1777,size=2g",
                "--memory", c["memory"], "--memory-swap", c["memory"],
                "--cpus", str(c["cpus"]), "--pids-limit", str(c["pids"]),
                # For when this process is killed. Later than the deadline, because
                # podman's kill looks like a check that failed.
                "--timeout", str(int(left) + 30),
                "--volume", f"{self.name}:/work",
                "--volume", f"radci-cache-{lane}:/cache",
                "--env", "HOME=/tmp", "--workdir", "/work",
                c["image"], "bash", "-euo", "pipefail", "-c", script, step, *args,
            ],
            stdin=stdin,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
        )  # fmt: skip
        reader = threading.Thread(target=self.copy_output, args=(process.stdout,))
        reader.start()
        try:
            code = self.wait(process)
        finally:
            if process.poll() is None:
                podman("rm", "--force", "--time", "0", self.name)
                process.wait()
            reader.join()
        self.log.note(f"{step}: exit code {code}")
        if time.monotonic() >= self.deadline:
            raise JobError(f"time limit of {c['timeout_minutes']} minutes reached")
        # podman's own failures, as opposed to the script's.
        if code == 125:
            raise JobError(f"podman could not run the {step} container")
        return code == 0

    def wait(self, process):
        while True:
            try:
                return process.wait(timeout=2)
            except subprocess.TimeoutExpired:
                if time.monotonic() >= self.deadline:
                    raise JobError("time limit reached") from None
                self.check_disk()

    def check_disk(self):
        """Volumes have no size limit of their own, so watch what is left."""
        floor = self.config["min_free_gb"]
        if shutil.disk_usage(Path.home()).free < floor * 10**9:
            raise JobError(f"less than {floor} GB of disk space left")

    def copy_output(self, stream):
        while data := stream.read1(65536):
            self.log.write(data)


def podman(*args):
    result = subprocess.run(["podman", *args], capture_output=True, text=True)
    if result.returncode != 0:
        raise JobError(f"podman {args[0]}: {result.stderr.strip()}")
    return result.stdout


def remove_leftovers():
    """Remove what this job, or an earlier one that was killed, left behind."""
    podman("rm", "--all", "--force", "--time", "0", "--filter", f"label={LABEL}")
    podman("volume", "prune", "--force", "--filter", f"label={LABEL}")


def require_firewall():
    """Refuse to run a job when the firewall for this user is not loaded.

    The firewall refuses this user's connections to the machine itself in a way
    that differs from a closed port, so one connection attempt tells them apart.
    """
    with socket.socket() as s:
        s.settimeout(5)
        code = s.connect_ex(("127.0.0.1", 1))
    if code != errno.EHOSTUNREACH:
        raise JobError("the radci firewall is not active, see radci-firewall.service")


def git(repo, *args):
    result = subprocess.run([*repo, *args], capture_output=True, text=True)
    if result.returncode != 0:
        raise JobError(f"git {args[0]}: {result.stderr.strip()}")
    return result.stdout


def commit_of(trigger):
    """The commit to test: the tip that was pushed, or the patch's newest."""
    source = trigger.get("patch") or trigger
    commit = source.get("after", "")
    if not re.fullmatch(r"[0-9a-f]{40}", commit):
        raise JobError(f"trigger names no commit: {commit!r}")
    return commit


def lane_of(repo, commit, branch):
    """Which build cache a commit may use.

    Only commits the delegates already accepted write the cache that later
    runs of the default branch read. An agent's push to its own copy of that
    branch arrives as the same kind of event, so ask the history instead.
    """
    merged = subprocess.run([*repo, "merge-base", "--is-ancestor", commit, branch])
    return "main" if merged.returncode == 0 else "patches"


def prune_logs(directory, keep):
    logs = sorted(directory.glob("*.log"), key=lambda p: p.stat().st_mtime)
    for path in logs[:-keep]:
        path.unlink()


def reply(**message):
    print(json.dumps(message), flush=True)


def main():
    config_path = os.environ.get("RADCI_CONFIG", "/etc/radci/job.toml")
    with open(config_path, "rb") as fh:
        config = tomllib.load(fh)
    trigger = json.loads(sys.stdin.readline())

    run_id = str(uuid.uuid4())
    reply(response="triggered", run_id={"id": run_id})

    logs = Path(config["log_dir"])
    logs.mkdir(parents=True, exist_ok=True)
    prune_logs(logs, config["keep_logs"])
    log = Log(logs / f"{run_id}.log", config["max_log_mb"] * 10**6)
    try:
        with open(logs / ".lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            passed = run_job(config, trigger, run_id, log)
    except JobError as e:
        log.note(f"error: {e}")
        print(f"job {run_id}: {e}", file=sys.stderr)
        return 2
    log.note("passed" if passed else "failed")
    reply(response="finished", result="success" if passed else "failure")
    return 0 if passed else 1


def run_job(config, trigger, run_id, log):
    rid = trigger["repository"]["id"]
    if rid != config["repository"]:
        raise JobError(f"repository {rid} is not the one configured")
    commit = commit_of(trigger)
    log.note(f"commit {commit}")

    storage = Path(os.environ.get("RAD_HOME", Path.home() / ".radicle"), "storage")
    repo = ["git", "--git-dir", str(storage / rid.removeprefix("rad:"))]
    branch = f"refs/heads/{trigger['repository']['default_branch']}"
    fetch = git(repo, "show", f"{branch}:{FETCH_SCRIPT}")
    check = git(repo, "show", f"{branch}:{CHECK_SCRIPT}")
    tree = git(repo, "rev-parse", "--verify", f"{commit}^{{tree}}").strip()
    lane = lane_of(repo, commit, branch)
    log.note(f"cache {lane}, scripts from {git(repo, 'rev-parse', branch).strip()}")

    require_firewall()
    remove_leftovers()
    job = Job(config, run_id, log)
    job.check_disk()
    try:
        return job.run(lane, tree, repo, fetch, check)
    finally:
        remove_leftovers()


if __name__ == "__main__":
    sys.exit(main())
