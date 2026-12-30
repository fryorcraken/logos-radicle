# Proposal

## Why

After Basecamp quits, or the module is unloaded, with the embedded node running,
the node cannot be started again (issue #54). Each core module runs in its own
`logos_host` process, so the node's threads end with it, but its control socket
file stays on disk. The next `startNode` fails with "another node appears to be
running", and the user has to delete a file by hand.

## What Changes

- The module stops its node when the host asks it to unload.
- Starting a node clears a control socket file that nobody is listening on. The
  unload hook cannot cover a killed process, and Basecamp 0.3.0 kills the module
  on every quit.
- No change to the module's callable methods or to any JSON shape.

## Capabilities

### New Capabilities

- `node-lifecycle`: what an unload does to a running embedded node, and what a
  start does about a node that died without cleaning up.

### Modified Capabilities

None.

## Impact

- `radicle/src/radicle_impl.{h,cpp}`: overrides the SDK's `aboutToUnload` hook.
- `radicle/rust-ffi/src/node.rs`: clears a dead socket before binding.
- Tests in `radicle/tests/test_radicle_impl.cpp` and
  `radicle/rust-ffi/tests/node_lifecycle.rs`.
