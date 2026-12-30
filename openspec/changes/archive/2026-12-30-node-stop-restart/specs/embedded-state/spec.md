# Spec Delta

## MODIFIED Requirements

### Requirement: An unencrypted identity starts its node without being asked

While `embedded` is in force, the state is stopped, the user has not stopped the
node, and `getEmbeddedIdentity()` reports `encrypted:false`, the surface MUST
issue `startNode` with an empty passphrase without the user acting. It MUST
issue it once per arrival in the stopped state, not again while it is
outstanding or after it is answered, until the state has left stopped and
returned. It MUST NOT start the node unasked in any other state or mode.

#### Scenario: A stopped node with an unencrypted key starts by itself

- **GIVEN** a repository list in `embedded` told `exists:true` with
  `encrypted:false`, and a node reporting `running:false` and `serving:false`
- **WHEN** the state is rendered, with no action taken
- **THEN** exactly one `startNode` call MUST have been issued
- **AND** its passphrase argument MUST be the empty string
- **AND** while that call is outstanding and the node still reports
  `running:false`, the rendered state MUST be the stopped one

#### Scenario: The automatic start is issued once, not on every reading

- **GIVEN** a repository list in `embedded` told `exists:true` with
  `encrypted:false` and a node reporting `running:false` and `serving:false`,
  whose `startNode` reply is withheld
- **WHEN** the backend reports the same node status a second and a third time
- **THEN** exactly one `startNode` call MUST have been issued

#### Scenario: A refused automatic start is reported as a refusal

- **GIVEN** a repository list in `embedded` told `exists:true` with
  `encrypted:false` and a stopped node, whose `startNode` is answered with a
  distinctive message
- **THEN** the rendered state MUST be the start-failed one
- **AND** that message MUST be displayed

#### Scenario: No automatic start where there is nothing to start

- **GIVEN** a repository list in `embedded` told `exists:false`
- **THEN** no `startNode` call MUST have been issued
- **AND WHEN** the same list is instead told a non-empty `pathsProblem`
- **THEN** no `startNode` call MUST have been issued
- **AND WHEN** the same list is instead told `exists:true` with
  `encrypted:false` and a node reporting `running:true` with `serving:false`
- **THEN** no `startNode` call MUST have been issued

#### Scenario: A node the user stopped is not started unasked

- **GIVEN** a repository list in `embedded` told `exists:true` with
  `encrypted:false` and a node the user has stopped
- **THEN** no `startNode` call MUST have been issued
- **AND** the named action MUST be the one that starts the node

#### Scenario: A node that stops in another mode is not started there

- **GIVEN** a running node with an unencrypted key, and the mode in force
  changed to `local`
- **WHEN** the node reports `running:false` and `serving:false`
- **THEN** no `startNode` call MUST have been issued
- **AND WHEN** the mode in force becomes `embedded` again
- **THEN** exactly one `startNode` call MUST have been issued

### Requirement: Only an action something can carry out is offered as enabled

The surface MUST render an action as enabled only when the request it emits
reaches something able to carry it out; otherwise it MUST NOT be enabled, and
the surface MUST say that the act is not yet available from here, not that it
failed or cannot be done. The setup, start and restart requests each reach a
host. This MUST be keyed on whether the request is hosted.

#### Scenario: An unhosted action is named but not enabled, and says so

- **GIVEN** a repository list in `embedded` told `exists:true` with a node
  reporting `running:true` and `serving:false` and no start outstanding, and
  told that the request to restart a node reaches nobody
- **THEN** the named action MUST be the one that restarts the node
- **AND** it MUST NOT be enabled
- **AND** the rendered text MUST state that restarting the node is not yet
  available from here
- **AND WHEN** the same list is told `exists:false`
- **THEN** the named action MUST be the one that opens the guided setup
- **AND** it MUST be enabled
- **AND** the rendered text MUST NOT state that it is unavailable

#### Scenario: Hosting an action is what enables it

- **GIVEN** a repository list in `embedded` told `exists:true` with a node
  reporting `running:true` and `serving:false`, and told that the request to
  restart a node reaches nobody
- **THEN** the named action MUST NOT be enabled
- **AND WHEN** the same list is told that the request to restart a node reaches
  a host, with nothing else changed
- **THEN** the named action MUST be enabled
- **AND** the rendered text MUST NOT state that it is unavailable

#### Scenario: An action that is not enabled emits no request

- **GIVEN** a repository list in `embedded` told `exists:true` with a node
  reporting `running:true` and `serving:false` and no start outstanding, and
  told that the request to restart a node reaches nobody
- **WHEN** the rendered action is taken
- **THEN** no request MUST have been emitted
- **AND** no `stopNode` call MUST have been issued

### Requirement: Each state names its own next action

Each state MUST carry its own sentence and name its own action: no identity,
opening the setup; stopped with an encrypted key, a passphrase and a start;
stopped by the user, a start; start failed, a start; not serving, a restart.
Blocked, starting, running and empty, and stopped with an unencrypted key the
user did not stop MUST name none; the last MUST NOT render a control duplicating
the start already issued. A state whose action nothing can carry out MUST still
name it.

#### Scenario: A stopped node with an unencrypted key offers no start control

- **GIVEN** a repository list in `embedded` told `exists:true` with
  `encrypted:false` and a node reporting `running:false` and `serving:false`,
  whose `startNode` reply is withheld
- **THEN** no control that starts the node MUST be rendered
- **AND** exactly one `startNode` call MUST have been issued

### Requirement: A node that has stopped serving reads as neither running nor stopped

When the node reports `running:true` with `serving:false` and no start is
outstanding, the surface MUST report that the node has stopped answering its
control socket while remaining loaded, and MUST NOT report it as running or as
stopped.

The action offered MUST be one that stops and then starts the node, rather than
a bare start. With an encrypted key it MUST ask for the passphrase that
start needs, and MUST NOT be enabled until one is typed.

#### Scenario: A non-serving node is reported as neither running nor stopped

- **GIVEN** a repository list in `embedded` told `exists:true` with a node
  reporting `running:true` and `serving:false`, and no start outstanding
- **THEN** the rendered sentence MUST state that the node has stopped answering
- **AND** the rendered sentence MUST state that it is still loaded
- **AND** the sentence rendered for a node reporting `serving:true` MUST differ
  from it
- **AND** the sentence rendered for a node reporting `running:false` and
  `serving:false` MUST differ from it

#### Scenario: The offered action restarts rather than starts

- **GIVEN** a repository list in `embedded` told `running:true` and
  `serving:false` with no start outstanding
- **THEN** the rendered action MUST differ from the action rendered when the
  node reports `running:false` and `serving:false`

#### Scenario: An encrypted restart carries the typed passphrase

- **GIVEN** a repository list in `embedded` told `encrypted:true` and a node
  reporting `running:true` and `serving:false`
- **THEN** a passphrase field MUST be present
- **AND** the action MUST NOT be enabled
- **AND WHEN** `correct horse battery` is typed and the action is taken
- **THEN** exactly one restart MUST have been requested, with that passphrase
