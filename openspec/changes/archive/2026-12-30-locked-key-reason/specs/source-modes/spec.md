## ADDED Requirements

### Requirement: The reason a key is locked fits the mode that asked

When the key of the mode's profile is encrypted and nothing available to the
module unlocks it, the refusal MUST be worded for that mode. In `local` it MUST
advise running `rad auth`. In `embedded` it MUST NOT mention `rad auth`, and
MUST state that the key is protected by a passphrase.

`getCapabilities().writeUnavailableReason` and the `error` of a refused write
MUST carry the same wording.

#### Scenario: One encrypted key is explained differently in each mode

- **GIVEN** an identity created by `createEmbeddedIdentity` with a non-empty
  passphrase, no `RAD_PASSPHRASE`, and no ssh-agent
- **WHEN** the mode is `embedded`
- **THEN** `getCapabilities().canWriteLocal` MUST be false
- **AND** `writeUnavailableReason` MUST contain `passphrase` and MUST NOT
  contain `rad auth`
- **AND WHEN** the mode is `local` with `radHome` set to that same home
- **THEN** `getCapabilities().canWriteLocal` MUST be false
- **AND** `writeUnavailableReason` MUST contain `rad auth`

### Requirement: Embedded can write once it has a plaintext key

In `embedded`, `getCapabilities().canWriteLocal` MUST be true once an identity
exists whose key is not encrypted, without a restart.

#### Scenario: Creating an identity without a passphrase enables writes

- **GIVEN** the mode is `embedded` and its home holds no identity
- **WHEN** `createEmbeddedIdentity(alias, "")` succeeds
- **THEN** `getCapabilities().canWriteLocal` MUST be true
- **AND** `writeUnavailableReason` MUST be the empty string
- **AND** `getEmbeddedIdentity().nodeId` MUST equal
  `getCapabilities().nodeId`
