#!/usr/bin/env -S python3 -I
"""Run adapter.py's jobs in real containers and try to break out of them.

Run as root on a machine with the CI user, its firewall and the job image in
place; tests/system-test.sh sets that up. The adapter itself runs as the CI user.
"""

import json
import os
import re
import shutil
import signal
import socket
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

USER = os.environ.get("RADCI_TEST_USER", "radci")
IMAGE = os.environ.get("RADCI_TEST_IMAGE", "localhost/radci-job")
FIREWALL = os.environ.get("RADCI_TEST_FIREWALL", "/etc/radci/firewall.nft")
ADAPTER = os.environ.get("RADCI_TEST_ADAPTER", "/usr/local/lib/radci/adapter.py")
RID = "rad:zTest"


def as_user(*args, **kwargs):
    uid = subprocess.check_output(["id", "-u", USER], text=True).strip()
    env = [f"XDG_RUNTIME_DIR=/run/user/{uid}", "RADCI_SECRET=do-not-leak"]
    kwargs.setdefault("cwd", "/")
    return ["runuser", "-u", USER, "--", "env", *env, *args], kwargs


def run_as_user(*args, **kwargs):
    command, kwargs = as_user(*args, **kwargs)
    return subprocess.run(command, capture_output=True, text=True, **kwargs)


class AdapterTest(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="radci-test-", dir="/var/tmp"))
        self.addCleanup(shutil.rmtree, self.dir)
        self.repo = self.dir / "rad/storage/zTest"
        self.work = self.dir / "work"
        self.git("init", "-q", "--bare", "-b", "main", self.repo, cwd=self.dir)
        self.git("init", "-q", "-b", "main", self.work, cwd=self.dir)
        self.config = {
            "repository": RID,
            "image": IMAGE,
            "log_dir": str(self.dir / "logs"),
            "keep_logs": 50,
            "max_log_mb": 1,
            "memory": "1g",
            "cpus": 2,
            "pids": 200,
            "timeout_minutes": 2,
            "min_free_gb": 1,
        }

    def git(self, *args, cwd=None):
        identity = ["-c", "user.name=t", "-c", "user.email=t@localhost"]
        return subprocess.check_output(
            ["git", *identity, *map(str, args)], cwd=cwd or self.work, text=True
        ).strip()

    def commit(self, branch="main", **files):
        """Commit files (named with _ for /) and copy the branch to storage."""
        names = {"check": "ci/radicle/check.sh", "fetch": "ci/radicle/fetch.sh"}
        for name, text in files.items():
            path = self.work / names.get(name, name)
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        self.git("add", "--all")
        self.git("commit", "-q", "--allow-empty", "-m", branch)
        # The last job gave storage to the CI user, and git distrusts that.
        subprocess.run(["chown", "-R", "root:root", self.repo], check=True)
        # Patches are not branches in Radicle's storage, so neither are they here.
        ref = "refs/heads/main" if branch == "main" else f"refs/namespaces/{branch}"
        self.git("push", "-q", self.repo, f"HEAD:{ref}")
        return self.git("rev-parse", "HEAD")

    def main(self, check, fetch="true", **files):
        return self.commit(check=check, fetch=fetch, **files)

    def patch(self, **files):
        return self.commit("patch", **files)

    def command(self, commit, event="patch", rid=RID):
        (self.dir / "job.toml").write_text(
            "".join(f"{k} = {json.dumps(v)}\n" for k, v in self.config.items())
        )
        rad = self.dir / "rad"
        for path in [self.dir, rad, *rad.rglob("*")]:
            shutil.chown(path, USER, USER)
        trigger = {"repository": {"id": rid, "default_branch": "main"}}
        trigger |= {"patch": {"after": commit}} if event == "patch" else {"after": commit}
        config = [f"RADCI_CONFIG={self.dir}/job.toml", f"RAD_HOME={self.dir}/rad"]
        return ["env", *config, "python3", "-I", ADAPTER], json.dumps(trigger) + "\n"

    def job(self, commit, **kwargs):
        """Run one job. Returns its exit code, its result and its log."""
        command, trigger = self.command(commit, **kwargs)
        done = run_as_user(*command, input=trigger, timeout=300)
        replies = [json.loads(line) for line in done.stdout.splitlines()]
        self.assertEqual(replies[0]["response"], "triggered", done.stderr)
        self.log = (self.dir / "logs" / f"{replies[0]['run_id']['id']}.log").read_text()
        result = replies[1]["result"] if len(replies) > 1 else None
        expected = {0: "success", 1: "failure", 2: None}
        self.assertEqual(result, expected[done.returncode], self.log + done.stderr)
        return result

    def assertPasses(self, commit, **kwargs):
        self.assertEqual(self.job(commit, **kwargs), "success", self.log)

    def assertCannotRun(self, commit, reason, **kwargs):
        self.assertIsNone(self.job(commit, **kwargs), self.log)
        self.assertRegex(self.log, reason)

    def leftovers(self):
        label = ["--filter", "label=radci-job", "--quiet"]
        containers = run_as_user("podman", "ps", "--all", *label).stdout
        return containers + run_as_user("podman", "volume", "ls", *label).stdout

    # What the result means

    def test_result_is_the_check_scripts_exit_code(self):
        self.main('grep -q good "/work/src/file"', file="good")
        self.assertPasses(self.patch(file="good too"))
        self.assertEqual(self.job(self.patch(file="bad")), "failure")
        self.assertEqual(self.leftovers(), "")

    def test_a_patch_cannot_replace_the_scripts(self):
        self.main("exit 1", "echo real fetch")
        commit = self.patch(check="exit 0", fetch="echo fake fetch")
        self.assertEqual(self.job(commit), "failure")
        self.assertIn("real fetch", self.log)
        self.assertNotIn("fake fetch", self.log)

    def test_a_patch_cannot_hide_files(self):
        self.main("test -e /work/src/failing_test")
        commit = self.patch(
            failing_test="x", **{".gitattributes": "failing_test export-ignore"}
        )
        self.assertPasses(commit)

    def test_failed_download_is_not_a_verdict(self):
        self.assertCannotRun(self.main("true", "exit 3"), "could not fetch")

    def test_other_repository_is_refused(self):
        self.assertCannotRun(self.main("true"), "not the one configured", rid="rad:zOther")

    # What a job can reach

    def test_a_job_sees_nothing_of_the_machine(self):
        script = r"""
            refused() { if "$@"; then echo "ALLOWED: $*"; exit 1; fi; }
            test "$(id -u)" = 1000
            grep -q '^CapBnd:\s0*$' /proc/self/status
            grep -q '^NoNewPrivs:\s1$' /proc/self/status
            refused touch /usr/x
            env > /tmp/env
            refused grep -i 'secret\|proxy\|rad_home' /tmp/env
            for path in /home/*/.radicle /run/user /etc/radci; do refused ls "$path"; done
            # Every mount is podman's own or one of the two volumes.
            awk '{ print $2 }' /proc/mounts > /tmp/mounts
            refused grep -vE '^/(proc|sys|dev|etc|run|tmp|var/tmp|work|cache|$)' /tmp/mounts
            echo looked everywhere
        """
        self.assertPasses(self.main(script, script))
        self.assertEqual(self.log.count("looked everywhere"), 2, self.log)

    def test_check_step_has_no_network(self):
        self.assertPasses(self.main("test \"$(ls /sys/class/net)\" = lo"))

    def test_fetch_step_cannot_reach_private_addresses(self):
        # An address the container does not share, as another machine's would be.
        private = "10.99.0.1"
        on_lo = [f"{private}/32", "dev", "lo"]
        subprocess.run(["ip", "address", "add", *on_lo], check=True)
        self.addCleanup(subprocess.run, ["ip", "address", "del", *on_lo])
        with socket.create_server(("0.0.0.0", 0)) as server:
            port = server.getsockname()[1]
            # The control: the listener answers a user the firewall ignores.
            socket.create_connection((private, port), timeout=5).close()
            hosts = f"{private} 127.0.0.1 host.containers.internal"
            fetch = f"""
                for h in {hosts}; do
                  if timeout 5 bash -c "exec 3<>/dev/tcp/$h/{port}"; then
                    echo "REACHED $h"; exit 1
                  fi
                  echo "blocked $h"
                done
            """
            self.assertPasses(self.main("true", fetch))
        self.assertEqual(self.log.count("\nblocked "), len(hosts.split()), self.log)

    def test_no_job_runs_without_the_firewall(self):
        commit = self.main("true")
        subprocess.run(["nft", "delete", "table", "inet", "radci"], check=True)
        try:
            self.assertCannotRun(commit, "firewall is not active")
        finally:
            subprocess.run(["nft", "-f", FIREWALL], check=True)
        self.assertPasses(commit)

    def test_patches_never_write_the_cache_of_main(self):
        mark = 'cat /cache/mark-* || true; cp /work/src/who "/cache/mark-$(cat /work/src/who)"'
        run_as_user("podman", "volume", "rm", "radci-cache-main", "radci-cache-patches")
        main = self.main(mark, who="main\n")
        self.assertPasses(main, event="push")
        # An agent's push to its own `main` is a push event too.
        own_main = self.patch(who="agent\n")
        self.assertPasses(own_main, event="push")
        self.assertNotIn("\nmain\n", self.log)
        self.assertPasses(own_main)
        self.assertIn("\nagent\n", self.log)
        self.assertPasses(main, event="push")
        self.assertIn("\nmain\n", self.log)
        self.assertNotIn("\nagent\n", self.log)

    # Limits

    @unittest.skipUnless(
        Path("/sys/fs/cgroup/cgroup.controllers").exists(), "needs cgroup v2"
    )
    def test_memory_processes_and_cpu_are_limited(self):
        self.config |= {"memory": "300m", "pids": 50}
        self.main(
            "cd /sys/fs/cgroup; cat memory.max memory.swap.max pids.max cpu.max;"
            "python3 -c 'bytearray(600 * 2**20)' && exit 1; echo memory refused;"
            "for i in $(seq 100); do sleep 5 & done 2>&1 | head -1; exit 1"
        )
        self.assertEqual(self.job(self.patch(x="1")), "failure")
        self.assertIn("314572800\n0\n50\n200000 100000\n", self.log)
        self.assertIn("memory refused", self.log)
        self.assertIn("Resource temporarily unavailable", self.log)

    def test_time_is_limited(self):
        self.config["timeout_minutes"] = 0.2
        started = time.monotonic()
        self.assertCannotRun(self.main("sleep 100"), "time limit")
        self.assertLess(time.monotonic() - started, 60)
        self.assertEqual(self.leftovers(), "")

    def test_a_full_disk_stops_the_job(self):
        self.config["min_free_gb"] = 10**6
        self.assertCannotRun(self.main("true"), "disk space")

    def test_log_is_limited_and_harmless(self):
        self.main(r"printf 'a\033]0;title\007b\n'; head -c 5000000 /dev/zero | tr '\0' x")
        self.assertPasses(self.patch(x="1"))
        self.assertIn("a]0;titleb\n", self.log)
        self.assertIn("log cut off", self.log)
        self.assertLess(len(self.log), 1_200_000)

    def test_next_job_cleans_up_after_a_killed_one(self):
        self.main("sleep 60")
        command, trigger = self.command(self.patch(x="1"))
        args, kwargs = as_user(*command)
        killed = subprocess.Popen(
            args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            text=True, start_new_session=True, **kwargs,
        )  # fmt: skip
        killed.stdin.write(trigger)
        killed.stdin.close()
        run_id = json.loads(killed.stdout.readline())["run_id"]["id"]
        log = self.dir / "logs" / f"{run_id}.log"
        for _ in range(60):
            if log.exists() and re.search("check: starting", log.read_text()):
                break
            time.sleep(1)
        time.sleep(3)
        os.killpg(killed.pid, signal.SIGKILL)
        killed.wait()
        killed.stdout.close()
        self.assertNotEqual(self.leftovers(), "")
        self.assertPasses(self.main("true"))
        self.assertEqual(self.leftovers(), "")


if __name__ == "__main__":
    unittest.main(verbosity=2)
