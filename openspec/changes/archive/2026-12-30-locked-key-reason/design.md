# Design

## Decision 1: the caller supplies the sentence

The signer in `cobwrite.rs` knows that the key is locked. It does not know
which mode asked. `storeForSettings` knows the mode, and already sets
`NodePaths::absentProfileReason` there for the same purpose. So the sentence is
a second field, `NodePaths::lockedKeyReason`, passed through `LocalStore` and
`LocalWriter` to the three write entry points. Empty selects the existing
wording, which Local uses.

Rejected:

- **Replace the text in `getCapabilities()`.** The two writes return the same
  refusal and would still advise `rad auth`. It would also have to recognise
  the locked case by matching prose.
- **Pass the mode to Rust.** Every later mode would then edit the signer.

`LocalWriter`'s parameter has no default value. Production code builds a
`LocalWriter` in three places, and a default would let one of them drop the
sentence without a compile error.

## Decision 2: what the Embedded sentence tells the user to do

Nothing in Embedded unlocks the key for posting today, and entering the
passphrase to start the node does not. The sentence says so and names the one
route that works: Local, for a user who runs a node of their own. It says that
Local posts as that other identity, because the user would otherwise find out
from the published comment.

It does not suggest a new identity without a passphrase. Identity creation
refuses an occupied home, so that would mean deleting a signing key.

The ssh-agent error is left out of the Embedded sentence. The agent is still
tried, so a key loaded there by hand signs.

## Tests

`the_rad_auth_advice_for_a_locked_key_is_given_in_local_and_not_in_embedded`
reads one encrypted home in both modes, so only the mode can change the
wording. It was run against the code before the fix and failed.
