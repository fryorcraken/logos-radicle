# Set up the embedded node

The user lets Basecamp run a Radicle node of its own. A four-step setup creates a new identity in a home that belongs to the module, and the node then runs inside Basecamp.

## Sub-features

- `embedded-empty` explains what Embedded is before anything is set up, and offers the setup.
- `embedded-cancel` closes the setup and creates nothing.
- `embedded-create` creates the identity, with or without a passphrase.
- `embedded-run` starts the node and shows its DID in the header.
- `embedded-separate` leaves the user's own profile alone.

## How to get to it (user POV)

- Choose `Embedded` in the header, then `Set up the embedded node`.
- Choose `Settings`, the Embedded card, `Back`, then `Set up the embedded node`.

## Driving it with drive.mjs

Preconditions:

- Baseline. `--seeded` is needed only for `embedded-separate`.
- No embedded identity: each `start` begins without one.

- **Empty state.** Run `drive click sourceToggle_embedded`, then `drive wait "root.reposEmbeddedState === 'noIdentity'"` and `drive shot embedded-empty`.
- **Cancel.** Run `drive click embeddedStateAction`, `drive wait root.setupShown`, `drive click wizardClose` and `drive wait "!root.setupShown"`. `root.reposEmbeddedState` is still `noIdentity`.
- **Identity step.** Run `drive click embeddedStateAction`, `drive wait root.setupShown` and `drive shot identity-step`. With Embedded already chosen, the setup opens on step 3 of 4. The home it names is under `tmp/verify-radicle/`.
- **Create without a passphrase.** Run `drive click identityPassphraseSwitch`, `drive click identityAlias`, `drive type verifier` and `drive click identityForward`. Then `drive list` shows `wizardStepLabel` as `Step 4 of 4`.
- **Finish and run.** Run `drive click wizardNext`, `drive wait "root.embeddedRunning && root.embeddedServing" 30` and `drive shot embedded-running`. The header shows a new DID and the list says there are no repositories yet.
- **Separate from Local.** Note `drive state root.nodeIdentity`, run `drive click sourceToggle_local` and `drive wait "root.localAvailable"`. `root.nodeIdentity` is a different DID, and `drive cobs` is unchanged.

## Gotchas

- `root.embeddedIdentityExists` updates when the setup closes, not when the identity is created. Use the step label inside the setup.
- Finishing the setup starts the node. There is no separate start button to click in this path.
- The setup covers the header. `click` refuses the mode switch until it is closed.
- The node dials public peers once it runs. It has its own throwaway identity, but it is real network traffic.
