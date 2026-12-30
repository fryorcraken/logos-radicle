# node-control Specification

## Purpose

Define how a user stops, starts and restarts the node this module runs, from
the Node section of Settings. What the repository list says about that node, and
the start it issues by itself, are `embedded-state`'s.

## Requirements

### Requirement: Settings says what the module's node is doing

Settings MUST carry a Node section that states, in every mode, whether the
module's node is running, running but no longer answering, or stopped, and
whether an act on it is outstanding. The section MUST read the node's status
when Settings is opened and again when an act on the node is answered.

#### Scenario: The section follows the node

- **GIVEN** the Node section in `embedded` with a node reporting
  `running:true` and `serving:true`
- **THEN** it MUST state that the node is running
- **AND WHEN** the node reports `running:true` and `serving:false`
- **THEN** it MUST state that the node has stopped answering
- **AND WHEN** the node reports `running:false` and `serving:false`
- **THEN** it MUST state that the node is stopped

### Requirement: The section offers only the acts that can succeed

While the node is running, the section MUST offer a stop in every mode. A start
or a restart MUST be offered only in `embedded` with an identity: a restart
while the node is running, a start while it is not. While an act is outstanding
no act MUST be enabled.

#### Scenario: Another mode can stop the node but not start it

- **GIVEN** a node started in `embedded` and still running, and the mode in
  force changed to `local`
- **THEN** the section MUST offer a stop
- **AND** it MUST NOT offer a restart
- **AND WHEN** the stop is taken and answered
- **THEN** exactly one `stopNode` call MUST have been issued
- **AND** no start MUST be offered

#### Scenario: A home with no identity offers nothing

- **GIVEN** the Node section in `embedded` told `exists:false`, with no node
  running
- **THEN** no stop, start or restart MUST be offered

#### Scenario: Nothing goes out under an outstanding act

- **GIVEN** a restart whose `stopNode` has not been answered
- **WHEN** a stop, a start and a further restart are requested
- **THEN** no further call MUST have been issued

### Requirement: A stopped node stays stopped until it is started

After a stop the user asked for, the module MUST NOT start the node until the
user starts it or the module is opened again. This MUST hold from when the stop
is issued.

#### Scenario: A stop is not undone by the automatic start

- **GIVEN** a running node with an unencrypted key in `embedded`
- **WHEN** the user stops it and the node then reports `running:false`
- **THEN** no `startNode` call MUST have been issued
- **AND WHEN** the user starts it
- **THEN** exactly one `startNode` call MUST have been issued

### Requirement: A restart is a stop and then a start

A restart MUST issue `stopNode`, and `startNode` only once the stop has been
answered without a refusal. A `stopped:false` answer means nothing was running
and MUST NOT end the restart.

#### Scenario: The start waits for the stop

- **GIVEN** a running node
- **WHEN** the user restarts it and `stopNode` has not been answered
- **THEN** no `startNode` call MUST have been issued
- **AND WHEN** the stop is answered with `stopped:true`
- **THEN** exactly one `startNode` call MUST have been issued

#### Scenario: Nothing to stop does not end the restart

- **GIVEN** a restart whose `stopNode` is answered with `stopped:false`
- **THEN** exactly one `startNode` call MUST have been issued

### Requirement: A refused stop and a refused start read differently

A refusal MUST be displayed in the backend's words, under a sentence of its own
for each act: a node that did not stop may still hold its socket and storage,
and one that did not start holds neither. A refused stop MUST end a restart. The
next act issued MUST clear the refusal.

#### Scenario: A refused stop ends the restart

- **GIVEN** a restart whose `stopNode` is answered with `{"error":"..."}`
- **THEN** no `startNode` call MUST have been issued
- **AND** that message MUST be displayed as a stop that failed

#### Scenario: A restart refused at its start says the start failed

- **GIVEN** a restart whose stop succeeded and whose `startNode` is answered
  with `{"error":"..."}`
- **THEN** that message MUST be displayed as a start that failed
- **AND** the section MUST state that the node is stopped

### Requirement: A restart of an encrypted node asks for its passphrase first

With an encrypted key, a restart MUST NOT issue `stopNode` until a passphrase
has been typed, and MUST start the node with that passphrase. The passphrase
MUST NOT be displayed, and MUST NOT be kept once the restart is issued. A stop
MUST NOT ask for one.

#### Scenario: A restart without a passphrase leaves the node running

- **GIVEN** a running node with an encrypted key and nothing typed
- **WHEN** a restart is requested
- **THEN** no `stopNode` call MUST have been issued
- **AND WHEN** `correct horse` is typed and a restart is requested
- **THEN** one `stopNode` call and then one `startNode` call MUST have been
  issued, the latter with `correct horse`
- **AND** the passphrase field MUST be empty
