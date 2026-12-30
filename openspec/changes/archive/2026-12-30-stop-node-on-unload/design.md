# Design

## Context

The issue asked whether a stop could run from `~RadicleImpl()` without
confusing the generator that scans the header's `public:` section, and pointed
at an unload hook in the SDK. The module-builder 0.3.0 this repo pins locks
logos-cpp-sdk at `fb88c7d`, the commit that carries the hook, so no stack bump
is needed.

## Decisions

### The SDK hook, not a destructor

`LogosModuleContext::aboutToUnload()` is called by `logos_host` after its event
loop returns and before anything is torn down. The generator reserves the name,
so it never becomes an RPC method.
`~RadicleImpl()` would run later, during static destruction, and carries the
scan risk the issue describes. It was not tried.

### Synchronous, not asynchronous

`EmbeddedNode::stop()` waits up to 10 seconds. The host allows 10 seconds for
an asynchronous answer and 12 before SIGKILL, so a second thread that calls
`unloadFinished()` would buy no more time. The hook blocks and answers
`Synchronous`.

### No event

`stopNode()` announces `localAvailabilityChanged`. The hook calls
`EmbeddedNode::stop()` directly, because the process is about to end and nothing
is left to re-render.

### A start clears a dead socket

The hook was tried alone first, and in Basecamp 0.3.0 the bug stayed on quit. A
trace shows the module's process killed with SIGKILL as a Basecamp thread exits,
before any SIGTERM reaches it: `logos_host` arms `PR_SET_PDEATHSIG`, which fires
on the exit of the spawning thread. Nothing in the module can run at that point,
so the next start has to recover.

Only `ECONNREFUSED` from a file that is a socket counts as dead. A socket that
answers is refused as before. Removing the file unconditionally, as
`radicle-node --force` does, was rejected: the path can be shared, and it would
cut off a live node.

## Risks

- A node with a fetch in flight could take longer than 10 seconds to stop. That
  cost is unmeasured. The process then ends anyway, and the next start recovers.
- Two processes starting on one dead socket at the same instant can race between
  the probe and the removal.
