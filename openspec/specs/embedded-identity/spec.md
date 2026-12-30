# embedded-identity Specification

## Purpose
Create and report the embedded node's Radicle identity without the `rad`
binary, in a home this module derives for itself, refusing every operation
that could overwrite a signing key or point key creation at a home the module
does not own.

## Requirements

### Requirement: Neither identity method takes a home

`getEmbeddedIdentity()` and `createEmbeddedIdentity(alias, passphrase)` MUST
NOT accept a Radicle home as a parameter. Both MUST resolve the embedded home
themselves, from the module's data directory alone.

The embedded home MUST be derived from `XDG_DATA_HOME`, falling back to
`$HOME/.local/share` when `XDG_DATA_HOME` is unset. The derivation MUST NOT
consult `RAD_HOME`, and MUST NOT consult `$HOME/.radicle`.

#### Scenario: The reported home is the module's, not the environment's node

- **WHEN** `RAD_HOME` names a readable Radicle profile at one path and
  `XDG_DATA_HOME` names a different directory
- **THEN** `getEmbeddedIdentity()` MUST report `home` derived from the
  `XDG_DATA_HOME` directory
- **AND** the reported `home` MUST NOT equal the path `RAD_HOME` names

#### Scenario: Creation writes only into the embedded home

- **WHEN** `RAD_HOME` names a scratch directory holding no profile,
  `XDG_DATA_HOME` names a different directory, and
  `createEmbeddedIdentity("tester", "")` succeeds
- **THEN** `keys/radicle.pub` MUST exist under the embedded home derived from
  `XDG_DATA_HOME`
- **AND** neither `keys` nor `config.json` MUST exist under the path
  `RAD_HOME` names

#### Scenario: A view cannot name the home

- **WHEN** a caller invokes either identity method across the module boundary
- **THEN** the method signature MUST expose no home argument, so no argument
  value can change which directory is read or written

### Requirement: Reporting what the embedded home holds

`getEmbeddedIdentity()` MUST report the embedded home without creating,
modifying or deleting anything in it, as
`{"home":"<path>","exists":bool,"nodeId":"<did>","encrypted":bool,"problem":""}`.

`exists` MUST be true only when `keys/radicle.pub` and `config.json` are both
present. `nodeId` MUST be the DID form, read from the public key, and `""`
when `exists` is false. `encrypted` MUST report whether the signing key on disk
is sealed with a passphrase, and MUST be false when `exists` is false.

#### Scenario: No identity yet is the ordinary state

- **WHEN** the embedded home holds no key material
- **THEN** `getEmbeddedIdentity()` MUST return `exists:false`
- **AND** `nodeId` MUST be `""`
- **AND** `encrypted` MUST be false
- **AND** `problem` MUST be `""`
- **AND** `home` MUST be the non-empty embedded home path

#### Scenario: A complete identity is reported with its DID

- **WHEN** `createEmbeddedIdentity("tester", "")` has succeeded and returned a
  non-empty `nodeId`
- **THEN** a subsequent `getEmbeddedIdentity()` MUST return `exists:true`
- **AND** its `nodeId` MUST equal the `nodeId` the creation reported

#### Scenario: The reported encryption follows the key that was written

- **WHEN** `createEmbeddedIdentity("tester", "")` has succeeded
- **THEN** a subsequent `getEmbeddedIdentity()` MUST return `encrypted:false`
- **AND WHEN** an identity is instead created in a different home with
  `createEmbeddedIdentity("tester", "correct horse battery")`
- **THEN** `getEmbeddedIdentity()` against that home MUST return
  `encrypted:true`

#### Scenario: Reporting encryption needs no passphrase and no agent

- **WHEN** the embedded home holds an identity created with a passphrase, with
  no passphrase supplied through the environment and no ssh-agent reachable
- **THEN** `getEmbeddedIdentity()` MUST return `exists:true` with
  `encrypted:true`
- **AND** `problem` MUST be `""`
- **AND** the reply MUST NOT contain an `error` key

#### Scenario: A half-written home is not reported as occupied

- **WHEN** the embedded home holds `keys/radicle.pub` but no `config.json`
- **THEN** `getEmbeddedIdentity()` MUST return `exists:false`
- **AND** `nodeId` MUST be `""`
- **AND** `encrypted` MUST be false

#### Scenario: No data directory at all

- **WHEN** neither `XDG_DATA_HOME` nor `HOME` is set
- **THEN** `getEmbeddedIdentity()` MUST return `home:""` and `exists:false`
- **AND** `encrypted` MUST be false
- **AND** `problem` MUST be non-empty
- **AND** the reply MUST NOT contain an `error` key

### Requirement: Three home states, not two

The classification of an embedded home MUST distinguish three states:

- **Empty** — no `keys/radicle.pub`, whether or not the directory exists.
- **Complete** — `keys/radicle.pub` and `config.json` both present.
- **Partial** — `keys/radicle.pub` present, `config.json` absent.

`config.json` MUST be the completeness marker, and `storage/` MUST NOT be: it
is created before any key is written. A Partial home MUST report
`exists:false`.

#### Scenario: An existing but empty directory is not a profile

- **WHEN** the embedded home directory exists and is empty
- **THEN** it MUST classify as Empty
- **AND** `createEmbeddedIdentity("tester", "")` into it MUST succeed with
  `created:true`

#### Scenario: `storage/` is present in the Partial state

- **WHEN** a complete profile has been created and its `config.json` is then
  removed
- **THEN** `storage/` MUST still exist under that home
- **AND** `config.json` MUST NOT exist
- **AND** the home MUST classify as Partial rather than Complete

### Requirement: An occupied home is refused and never overwritten

`createEmbeddedIdentity(alias, passphrase)` MUST refuse a Complete home, leave
its key material byte-for-byte unchanged, and offer no `force` parameter or
other way to overwrite an identity.

The refusal MUST be `{"error":"..."}` naming the home that was in the way and
stating that creating another would overwrite a signing key that cannot be
recovered. It MUST happen before the home's directory tree is created or
modified.

#### Scenario: A second creation is refused and the first identity survives

- **WHEN** `createEmbeddedIdentity("tester", "")` has succeeded with node id
  `N`
- **AND** `createEmbeddedIdentity("someone-else", "")` is then called
- **THEN** the second reply MUST contain an `error`
- **AND** the error message MUST name the embedded home
- **AND** the error message MUST state that creating another would overwrite
  its signing key
- **AND** a subsequent `getEmbeddedIdentity()` MUST still report `nodeId` equal
  to `N`

#### Scenario: No force escape hatch exists

- **WHEN** a caller wishes to replace an existing embedded identity
- **THEN** the method signature MUST accept only `alias` and `passphrase`, so
  no argument value can turn the refusal into an overwrite

### Requirement: A half-created home is reported as recoverable, not occupied

`createEmbeddedIdentity` MUST refuse a Partial home with a message distinct from
the occupied-home refusal. It MUST describe the home as half-created, MUST state
that nothing has ever signed with the key material present, MUST name the `keys`
directory as the path to remove, and MUST NOT claim a signing key is at stake.

The module MUST NOT delete key material automatically. Removing the named path
MUST make creation succeed.

#### Scenario: The half-created refusal differs from the occupied refusal

- **WHEN** the embedded home holds key material but no `config.json`
- **AND** `createEmbeddedIdentity("tester", "")` is called
- **THEN** the reply MUST contain an `error`
- **AND** the message MUST describe the home as half-created
- **AND** the message MUST name the `keys` path to remove
- **AND** the message MUST NOT say that a signing key would be overwritten

#### Scenario: The named recovery works

- **WHEN** the embedded home is in the Partial state and the `keys` directory
  it names is removed
- **AND** `createEmbeddedIdentity("tester", "")` is then called
- **THEN** the reply MUST report `created:true` with a non-empty `nodeId`

#### Scenario: Key material is never deleted by the module

- **WHEN** `createEmbeddedIdentity` refuses a home in the Partial state
- **THEN** `keys/radicle.pub` MUST still exist under that home afterwards

### Requirement: Creation yields a distinct identity per home

Each identity created through `createEmbeddedIdentity` or across the FFI
boundary MUST have a signing key derived from entropy read from the operating
system's random source, never from a fixed or pseudo-random seed. Both MUST
NOT accept an entropy source as an argument.

Two homes MUST therefore hold two different identities. The observable
statement is that the node ids differ: directory-shaped assertions cannot
distinguish this from a shared fixed seed.

#### Scenario: Two homes yield two different node ids

- **WHEN** an identity is created into home A and another into home B, where
  neither path is a prefix of the other
- **THEN** both replies MUST report non-empty `nodeId` values
- **AND** the two `nodeId` values MUST differ from each other
- **AND** each home MUST hold its own complete profile

#### Scenario: No caller can choose the entropy source

- **WHEN** a caller invokes `createEmbeddedIdentity` across the module
  boundary, or identity creation across the FFI boundary
- **THEN** both signatures MUST expose no argument naming or supplying an
  entropy source, so no argument value can change where the seed is read from

### Requirement: The created identity is real and readable

A successful `createEmbeddedIdentity` MUST return
`{"created":true,"nodeId":"did:key:z6Mk…","home":"<path>","alias":"<alias>","encrypted":bool}`.

`home` MUST be the embedded home the module derived, and `nodeId` MUST be
spelled as `getCapabilities().nodeId` spells it. An independent read of
`keys/radicle.pub` MUST yield the reported `nodeId`. The created profile MUST be
openable by the module's existing local read path.

#### Scenario: The reported identity is the one on disk

- **WHEN** `createEmbeddedIdentity("tester", "")` reports `nodeId` `N`
- **THEN** an independent read of that home's `keys/radicle.pub` MUST report
  `nodeId` `N`

#### Scenario: A fresh profile reads as an empty one, not as a failure

- **WHEN** an identity has just been created into an empty embedded home
- **AND** the local read path lists that home's repositories
- **THEN** the reply MUST NOT contain an `error`
- **AND** it MUST list zero repositories

### Requirement: The passphrase decides whether the profile can sign

`createEmbeddedIdentity` MUST treat an empty `passphrase` as no passphrase and
write the signing key unencrypted; a non-empty one MUST encrypt it. The reply's
`encrypted` MUST agree with the key on disk.

An unencrypted key MUST be signable at once, with no prompt. An encrypted key
MUST NOT be: with no passphrase in the environment and no agent holding it, a
write probe MUST report that it cannot write. Reads MUST NOT require the
passphrase: the identity MUST stay visible while the key is locked.

#### Scenario: An empty passphrase yields an immediately signable profile

- **WHEN** `createEmbeddedIdentity("tester", "")` is called with an empty
  passphrase
- **THEN** the reply MUST report `encrypted:false`
- **AND** a write probe against that home MUST report that a write could
  succeed

#### Scenario: A passphrase yields a profile that cannot write until unlocked

- **WHEN** `createEmbeddedIdentity("tester", "correct horse battery")` is
  called
- **AND** no passphrase is available through the environment or an agent
- **THEN** the reply MUST report `encrypted:true`
- **AND** a write probe against that home MUST report that a write could not
  succeed

#### Scenario: `canWriteLocal` follows the passphrase in Embedded mode

- **WHEN** the module is in `embedded` mode and the embedded identity was
  created with an empty passphrase
- **THEN** `getCapabilities().canWriteLocal` MUST be true
- **AND WHEN** the embedded identity was instead created with a non-empty
  passphrase and nothing can supply it
- **THEN** `getCapabilities().canWriteLocal` MUST be false with a non-empty
  `writeUnavailableReason`

#### Scenario: The identity stays visible while the key is locked

- **WHEN** the embedded identity was created with a non-empty passphrase and
  nothing can supply it
- **THEN** `getEmbeddedIdentity()` MUST still report `exists:true` with the
  created `nodeId`

### Requirement: The alias is validated before anything is created

`createEmbeddedIdentity` MUST validate `alias` before creating the home
directory tree. An alias the `radicle` crate does not accept — one containing
whitespace, for instance — MUST be refused with an `{"error":"..."}` reply that
passes through the crate's own statement of the rule rather than paraphrasing
it.

A refused call MUST leave no home directory behind.

#### Scenario: A bad alias creates nothing

- **WHEN** `createEmbeddedIdentity("not a valid alias", "")` is called against
  a home that does not yet exist
- **THEN** the reply MUST contain an `error`
- **AND** the home directory MUST NOT exist afterwards

### Requirement: Creation is refused when no home can be resolved

When neither `XDG_DATA_HOME` nor `HOME` is set, `createEmbeddedIdentity` MUST
return `{"error":"..."}` naming the missing environment as the reason, and MUST
create nothing anywhere — in particular not in whatever profile `RAD_HOME`
names.

Unlike `getEmbeddedIdentity`, which reports this as a `problem`, creation MUST
report it as an error: the caller asked for a write that did not happen.

#### Scenario: No data directory means no key is written anywhere

- **WHEN** neither `XDG_DATA_HOME` nor `HOME` is set, `RAD_HOME` names a
  readable profile directory, and `createEmbeddedIdentity("tester", "")` is
  called
- **THEN** the reply MUST contain an `error`
- **AND** no `keys` directory MUST appear under the path `RAD_HOME` names

### Requirement: Creation does not change the mode, and repoints only in Embedded

`createEmbeddedIdentity` MUST succeed whichever mode is in force, and MUST NOT
change the persisted mode.

When `embedded` is the mode in force, a successful creation MUST repoint this
instance's local store at the new identity without a restart, and MUST announce
the changed capabilities. When any other mode is in force it MUST NOT repoint
the local store: the module MUST go on reading the home that mode resolved.

#### Scenario: In Embedded, the new identity is readable at once

- **WHEN** the mode is `embedded`, `getCapabilities().localAvailable` is false,
  and `createEmbeddedIdentity("tester", "")` succeeds
- **THEN** `getCapabilities().localAvailable` MUST become true without a
  restart
- **AND** `getCapabilities().nodeId` MUST equal the created `nodeId`

#### Scenario: In Local, creating an embedded identity changes nothing on screen

- **WHEN** the mode is `local` with `radHome` resolved to the user's own
  profile, and `createEmbeddedIdentity("tester", "")` succeeds
- **THEN** `getCapabilities().mode` MUST still be `local`
- **AND** `getCapabilities().radHome` MUST still be the user's own profile
  path
- **AND** `getEmbeddedIdentity().exists` MUST be true, so the identity really
  was created elsewhere

### Requirement: The embedded identity is a new one and must be stated as such

The identity `createEmbeddedIdentity` creates MUST be a new DID, distinct from
any the user already holds, and the reply MUST carry its `nodeId`. A view MUST
state that it is a separate identity.

Where the module explains why writes are unavailable in Embedded before an
identity exists, the explanation MUST name the embedded home, MUST say it is a
separate identity from any Radicle node already running, and MUST NOT advise
running `rad auth`.

#### Scenario: The absent-identity explanation fits Embedded, not Local

- **WHEN** the mode is `embedded` and no embedded identity has been created
- **THEN** `getCapabilities().writeUnavailableReason` MUST be non-empty
- **AND** it MUST contain the resolved `radHome`
- **AND** it MUST state that this is a separate identity
- **AND** it MUST NOT mention `rad auth`

### Requirement: Every failure crosses the boundary as JSON

Neither identity method may propagate a panic or an unwind across the FFI
boundary. Every call MUST return a well-formed JSON string: either the
documented success shape or `{"error":"..."}`.

An unusable home — a null pointer, or a path that cannot be created — MUST come
back as an error object rather than as a crash, an empty string or malformed
JSON.

#### Scenario: An uncreatable home answers with an error object

- **WHEN** identity creation is invoked across the FFI boundary with a null
  home pointer, and again with a home under a path that cannot be created
- **THEN** each call MUST return a non-null, parseable JSON string
- **AND** each MUST carry a string `error` field

### Requirement: A relative home is refused rather than resolved

The identity-creation backend MUST refuse a home that is not an absolute path,
with an error saying the path must be absolute, and MUST create nothing.

A relative path would be resolved against a working directory this module does
not control — a Basecamp-launched module's current directory is not something
the user chose or can see — so the same configured value would name a different
home depending on how the module was started.

#### Scenario: A relative home creates nothing under the working directory

- **WHEN** identity creation is invoked with a relative home path
- **THEN** the reply MUST contain an `error` whose message says the path must
  be absolute
- **AND** no directory at that relative path MUST exist under the process's
  working directory afterwards

### Requirement: Reporting encryption leaves the key untouched

Determining `encrypted` MUST NOT require a passphrase, an ssh-agent, or any
attempt to load or use the private key. Reporting it MUST NOT unseal, rewrite
or otherwise alter the key.

#### Scenario: A report leaves the sealed key as it was

- **GIVEN** an embedded home holding an identity created with the passphrase
  `correct horse battery`
- **WHEN** `getEmbeddedIdentity()` is called
- **THEN** every file under that home's `keys` directory MUST be byte-for-byte
  what it was before the call
- **AND** the reply MUST report `encrypted:true`

### Requirement: An unreadable key is not reported as unencrypted

When the signing key cannot be read, `getEmbeddedIdentity()` MUST report
`encrypted:false` with a non-empty `problem`, so that an unreadable key and an
unencrypted one are never reported alike.

#### Scenario: An unreadable key carries a problem

- **GIVEN** an embedded home holding a complete identity whose private key file
  exists but cannot be read by the module
- **WHEN** `getEmbeddedIdentity()` is called
- **THEN** `encrypted` MUST be false
- **AND** `problem` MUST be non-empty
- **AND WHEN** the same home's key is readable and unencrypted
- **THEN** `encrypted` MUST be false
- **AND** `problem` MUST be `""`

### Requirement: No data directory is an answer, not an error

When neither `XDG_DATA_HOME` nor `HOME` is set, `getEmbeddedIdentity()` MUST
return `home:""`, `exists:false`, `nodeId:""`, `encrypted:false` and a non-empty
`problem`. It MUST NOT return an `{"error":"..."}` object.

#### Scenario: No data directory still reports every field

- **WHEN** neither `XDG_DATA_HOME` nor `HOME` is set
- **THEN** `getEmbeddedIdentity()` MUST return `nodeId` as `""`
- **AND** the reply MUST contain each of `home`, `exists`, `nodeId`,
  `encrypted` and `problem`

### Requirement: canWriteLocal is not a substitute for the encrypted field

`getCapabilities().canWriteLocal` MUST NOT be treated as a substitute for
`getEmbeddedIdentity().encrypted`.

#### Scenario: A key that cannot sign is not taken for an encrypted one

- **GIVEN** a repository list in `embedded` told `exists:true` with
  `encrypted:false`, a node reporting `running:false` and `serving:false`, and
  capabilities reporting `canWriteLocal:false`
- **THEN** a `startNode` call with an empty passphrase MUST have been issued
- **AND** no field for a passphrase MUST be present

### Requirement: A failed entropy draw creates no key

The identity-creation backend MUST fail with `{"error":"..."}` when its entropy
source cannot be opened, reports an error other than an interruption, or ends
before supplying a seed's 32 bytes. A short seed MUST NOT be padded, truncated
or completed from elsewhere. The error MUST state that the entropy for a new
key could not be read and MUST include the text of any error that opening or
reading the source reported.

A failed draw MUST write no key material and MUST leave the home Empty.

#### Scenario: A source that cannot be opened creates no key

- **WHEN** the identity-creation backend creates an identity into an empty
  home, drawing from a source whose opening reports an error
- **THEN** the reply MUST contain an `error`
- **AND** the error message MUST state that the entropy for a new key could not
  be read
- **AND** the error message MUST include the text of the opening error
- **AND** the reply MUST NOT contain `created` or `nodeId`
- **AND** no file MUST exist under that home's `keys` directory

#### Scenario: A source that ends after 16 bytes creates no key

- **WHEN** the identity-creation backend creates an identity into an empty
  home, drawing from a source that supplies 16 bytes and then reports end of
  input
- **THEN** the reply MUST contain an `error`
- **AND** the error message MUST state that the entropy for a new key could not
  be read
- **AND** the reply MUST NOT contain `created` or `nodeId`
- **AND** no file MUST exist under that home's `keys` directory

#### Scenario: A source that fails mid-read creates no key

- **WHEN** the identity-creation backend creates an identity into an empty
  home, drawing from a source that supplies 16 bytes and then reports a read
  error
- **THEN** the reply MUST contain an `error`
- **AND** the error message MUST state that the entropy for a new key could not
  be read
- **AND** the error message MUST include the text of the read error
- **AND** no file MUST exist under that home's `keys` directory

#### Scenario: A failed draw leaves the home completable

- **WHEN** a creation into an empty home has failed because its source ended
  after 16 bytes
- **THEN** that home MUST classify as Empty
- **AND WHEN** an identity is then created into the same home from a source
  that supplies 32 bytes
- **THEN** the reply MUST report `created:true` with a non-empty `nodeId`

### Requirement: A seed supplied in pieces is a full read

The identity-creation backend MUST accept a seed whose 32 bytes arrive across
several reads, and MUST retry a read the source reports as interrupted rather
than fail it. The seed MUST be the first 32 bytes the source supplies, in the
order supplied, and once the source has supplied them the backend MUST NOT
read from it again, whether or not it would supply more, end or fail.

#### Scenario: A seed supplied in pieces is used whole

- **WHEN** identities are created into two empty homes from the same 32 bytes,
  one source supplying them in a single read and the other one byte per read
- **THEN** both replies MUST report `created:true`
- **AND** the two `nodeId` values MUST be equal

#### Scenario: An interrupted read is retried, not failed

- **WHEN** an identity is created into an empty home from a source that
  supplies 16 bytes, then reports one interrupted read, then supplies the
  remaining 16
- **THEN** the reply MUST report `created:true`
- **AND** its `nodeId` MUST equal the `nodeId` of an identity created into
  another empty home from the same 32 bytes supplied in a single read

#### Scenario: A source longer than a seed uses its first 32 bytes

- **WHEN** an identity is created into an empty home from a source that
  supplies 48 bytes and then reports end of input
- **THEN** the reply MUST report `created:true`
- **AND** its `nodeId` MUST equal the `nodeId` of an identity created into
  another empty home from the first 32 of those bytes supplied in a single read

#### Scenario: Nothing past the 32nd byte is read

- **WHEN** an identity is created into an empty home from a source that
  supplies 32 bytes and then reports a read error on every further read
- **THEN** the reply MUST report `created:true`
- **AND** its `nodeId` MUST equal the `nodeId` of an identity created into
  another empty home from the same 32 bytes supplied in a single read
- **AND** the source MUST have received no read after supplying its 32nd byte

### Requirement: Creating an identity leaves every other home untouched

Where neither home's path is a prefix of the other's, creating an identity into
one home through the identity-creation backend MUST NOT add or remove any entry
under the other home, MUST NOT change the bytes of any file under it, MUST NOT
change the permissions of any entry under it, and MUST NOT create the other
home's path when it does not exist. Timestamps and ownership are outside this
requirement.

#### Scenario: Creating into home A leaves home B's profile as it was

- **GIVEN** an identity has been created into home B
- **AND** every entry under home B has been recorded by its path relative to
  home B, with the permissions of each entry and the bytes of each file
- **AND** the record holds `keys/radicle`, `keys/radicle.pub` and
  `config.json`
- **WHEN** an identity is then created into home A, where neither path is a
  prefix of the other
- **THEN** the creation into home A MUST report a non-empty `nodeId`
- **AND** the entries under home B MUST be exactly the recorded ones, with
  none added and none removed
- **AND** every file under home B MUST be byte-for-byte what was recorded
- **AND** every entry under home B MUST carry the permissions that were
  recorded for it

#### Scenario: Creating into home B does not bring home A into being

- **GIVEN** home A's path does not exist
- **WHEN** an identity is created into home B, where neither path is a prefix
  of the other
- **THEN** home A's path MUST still not exist
