# Design

**1. A new adapter.** Of the existing ones, the native adapter runs a job with
no isolation, and the devcontainer adapter obeys `runArgs` and
`initializeCommand` from the patch, which reach the host. Ambient isolates well
in a virtual machine, but runs jobs without a network and needs an image built
its way.

**2. The network is on for downloads only.** podman's user network can reach the
home network and this machine, so a firewall is needed whenever a job has one.
Fetching in a step of its own means no code from a patch runs with a network.
The firewall then covers that step and the CI node.

**3. The adapter tests the firewall before each job.** The firewall is a system
service and the broker a user service, and systemd cannot make one require the
other. The refusal the firewall sends differs from a closed port, so one
connection attempt shows that the rules are loaded, without root.

**4. User services with lingering, not system services with `User=`.** podman
needs the user's own service manager to put limits on a rootless container.

**5. The source goes in as a git pack, not an archive.** `git archive` obeys
`export-ignore`, so a commit could hide a failing test from CI. A check that
calls `git grep` also needs a repository.

**6. Which cache a job uses comes from history, not from the event.** An agent's
push to its own copy of `main` is the same kind of event as the owner's.

**7. It lives in this repository for now.** `check.sh` has to, and the rest has
one user. The adapter names this repository only in its script paths, so it can
move out when a second one wants it.
