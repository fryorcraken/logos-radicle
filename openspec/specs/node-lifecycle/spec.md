# node-lifecycle Specification

## Purpose
Keep the embedded node startable from one session to the next: an unload stops
it, and a start recovers from a node whose process died without cleaning up.

## Requirements

### Requirement: Unloading the module stops its node

When the host asks the module to unload, the module MUST stop the node it
started, and MUST NOT report itself ready to be torn down while that node is
still stopping within its bounded stop time. A node stopped this way MUST leave
no control socket file behind. The unload MUST NOT be exposed as a method a
caller can invoke.

#### Scenario: A running node is stopped by an unload

- **WHEN** an embedded node is serving and the host asks the module to unload
- **THEN** the node MUST no longer be running or serving
- **AND** its control socket file MUST NOT exist

#### Scenario: The next session can start the node again

- **WHEN** a module was unloaded with its embedded node running, and a new
  module instance over the same settings starts the node
- **THEN** the start MUST succeed

#### Scenario: Unloading with no node running

- **WHEN** the host asks the module to unload and no node is running
- **THEN** the module MUST report itself ready at once

### Requirement: A dead node's socket file does not block a start

Starting a node MUST succeed when the control socket path holds a socket file
that nobody is listening on, such as one left by a killed process. A start MUST
NOT remove a socket that accepts a connection, and MUST NOT remove a file that
is not a socket; in both cases it MUST fail with an error.

#### Scenario: The previous process was killed

- **WHEN** a process was killed with its node running, and a node is started on
  the same control socket path
- **THEN** the start MUST succeed and the socket MUST accept connections

#### Scenario: Another node is listening

- **WHEN** a node is started on a control socket path another listener holds
- **THEN** the start MUST fail
- **AND** the other listener MUST still accept connections

#### Scenario: The path holds an ordinary file

- **WHEN** a node is started on a path that holds a regular file
- **THEN** the start MUST fail
- **AND** the file MUST be unchanged
