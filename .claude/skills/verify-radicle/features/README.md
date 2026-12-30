# Radicle verification map

The maintained list of what a user can do in Radicle, how they reach it, and how to prove it. Read this index, then follow the feature's file.

## Baseline preconditions

- `drive start --seeded` has returned, and `drive doctor` passes. `drive` is `node .claude/skills/verify-radicle/drive.mjs`, run from the repository root.
- The app opens in Explore on the repository list.
- The seeded profile holds one repository, `write-spec-fixture`, with one issue, a `src` folder and a `README.md`, two branches of its own and two of another peer.
- Explore needs `https://seed.radicle.xyz`. Without it the status strip shows an error and the list stays empty. Local and Embedded setup need no network.

## Driving conventions

- Treat every command as literal. Names are `objectName`s from `radicle-ui/src/qml/`.
- `drive wait` after each click. A mode switch and every load are backend round trips.
- Repeated rows share a name. Select one with `--text` or `--nth`.
- A label with no `objectName` is clicked with `click --text "LABEL"`, matched in full.
- Start each recipe from a fresh `start` unless its preconditions say otherwise.

## Proof and skip reporting

- Follow "Evidence" in [`SKILL.md`](../SKILL.md).
- Name the feature ID and the entry point beside each artefact.
- Report an entry point you could not reach with the command you ran and what was missing.

## Feature entry contract

Each file has an H1, one paragraph on what the user sees, then four H2s in this order: `Sub-features`, `How to get to it (user POV)`, `Driving it with drive.mjs`, `Gotchas`.

## Features

- [Browse a repository](./browse.md) covers the source modes, search, files, commits, issues and patches.
- [Switch branch](./branches.md) covers the picker, its peer groups and the reload.
- [Comment and open issues](./issues-write.md) covers both writes and when they are not offered.
- [Download for faster browsing](./download.md) covers the sync button's states.
- [Set up the embedded node](./embedded-node.md) covers the wizard, the new identity and the running node.
