# Proposal

## Why

An Embedded user can start their node and cannot stop or restart it
(issue #72). Restarting is the documented remedy when a node goes on dialling
an address a peer no longer has, and no error message suggests it.

## What Changes

- Settings gains a **Node** section, saying what the module's node is doing and
  offering Stop and Restart, or Start where it is stopped. Later node-panel
  pieces add to this section.
- A restart is a stop, then a start. A refused stop ends it, and the two
  refusals are worded apart.
- A restart of a node with an encrypted key asks for the passphrase first, and
  is not issued without one.
- A node the user stopped stays stopped. Embedded starts an unencrypted node
  whenever it finds one stopped, which would undo the stop at once.
- A node left running by a switch to another mode can be seen and stopped from
  Settings.
- The "Restart the node" action on the Embedded state panel is enabled.

Out of scope: stopping the node when the module unloads (#54), and how the
node itself stops.

## Capabilities

### New Capabilities

- `node-control`: stopping, starting and restarting the module's own node from
  Settings.

### Modified Capabilities

- `embedded-state`: the automatic start leaves a node the user stopped alone,
  that state names the start as its action, and a restart is hosted.

## Impact

- `radicle-ui/src/qml/`: `NodeControl.qml` and `NodeSection.qml` are new;
  `Main.qml`, `EmbeddedState.qml`, `RepoList.qml` and `SettingsPanel.qml`
  change.
- The core module, the `.rep` contract and the Rust node are unchanged.
