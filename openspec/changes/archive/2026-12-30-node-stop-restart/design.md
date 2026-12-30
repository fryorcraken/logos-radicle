# Design

## Context

`stopNode` and `startNode` both exist in the core and block until the node has
answered, up to 10 s and 20 s. What was missing is the sequencing and somewhere
to press. Nothing instantiates `Main.qml` under `qmltestrunner`, so a rule
written there can only be tested against a copy of itself.

## Decisions

### 1. The sequencing lives in the view, in `NodeControl.qml`

A `restartNode` in the core would be one call with one reply, and would have to
say which half refused inside its error. The view already has the two calls and
gets two replies. `NodeControl` holds one `phase` (idle, stopping, starting)
rather than a flag per act, so two acts cannot be outstanding together. The
backend calls are injected, so its tests run the code that ships.

### 2. A stop is held from the moment it is issued

Embedded starts an unencrypted node whenever it finds it stopped. A stop
followed by a status read is exactly that. `heldStopped` is set when the stop
is issued, not when it is answered, because a mode change or opening Settings
can read the status in between. It ends when anything issues a start. It is not
stored: opening the module again starts the node, as it always has.

### 3. An encrypted restart is refused before the stop, not after

With no passphrase the start is certain to fail, and by then a working node has
been stopped. A wrong passphrase cannot be caught this way: nothing in the
contract checks one without starting a node. It leaves the node stopped, with
the refusal shown and the field ready for another try.

### 4. The Node section is shown in every mode

`stopNode` is deliberately not gated on the mode, because switching mode does
not stop the node. The status is therefore read in every mode when Settings
opens, and the automatic start gained the mode in force as a term: a node seen
to stop while in Local must not be started against a mode that refuses it.

## Risks

- A refused stop may leave the node's threads alive with its handle gone. The
  message says so in the backend's words. The next start then reports the
  socket in use.
