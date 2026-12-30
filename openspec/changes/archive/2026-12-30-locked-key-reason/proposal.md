# A locked key's reason fits the mode

Issues #53 and #57.

## Why

In Embedded, a user whose key has a passphrase is told to run `rad auth` when
they try to post. That advice is wrong there. Embedded exists so that the user
never runs `rad`, and `rad auth` acts on a different home.

No test asserted `getCapabilities().canWriteLocal` true either. A module that
always answered false would have disabled every compose box and passed.

## What changes

- In Embedded, the refusal for a key that cannot be unlocked says that the
  embedded identity's key has a passphrase, that Basecamp cannot unlock it for
  posting yet, and that Local posts as the user's own node's identity.
- In Local, the refusal keeps its `rad auth` advice.
- Tests cover `canWriteLocal` true and false in Embedded, and the wording in
  both modes.

## Out of scope

Signing with an encrypted embedded key. The passphrase-backed signer planned
for v0.4.0 replaces this message.

## Impact

- Specs: `source-modes`.
- Code: `cobwrite.rs`, the three write entry points of the FFI, `NodePaths`,
  `LocalWriter`, `storeForSettings`.
