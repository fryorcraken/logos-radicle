# Switch branch

Inside a repository, the user opens the branch picker, sees branches grouped by whose node they come from, and picks one. The files and commits reload for that branch.

## Sub-features

- `branch-list` shows the default branch first, then `your node`, then each peer.
- `branch-pick` switches the branch and reloads the file tree.
- `branch-reset` returns to the default branch when another repository is opened.

## How to get to it (user POV)

- Open a repository and choose the branch picker at the right of its header.
- With the picker open, use the arrow keys and Enter.

## Driving it with drive.mjs

Preconditions:

- Baseline with `--seeded`, Local mode, and the seeded repository open. See [Browse a repository](./browse.md).
- `drive state root.branchLabel` prints `"master"`.

- **Open the picker.** Run `drive click branchPicker`, then `drive shot branches`. The picture shows `master` marked `default`, a `your node` group and one peer's group.
- **Pick a peer's branch.** Run `drive click --text their-work`, then `drive wait "root.branchLabel === 'their-work' && root.treeNames.indexOf('THEIR_WORK.md') >= 0"`. That file exists only on this branch, so it proves the tree reloaded.
- **Pick one of your own.** Run `drive click branchPicker`, `drive click --text feature/seeded` and `drive wait "root.branchLabel === 'feature/seeded' && root.treeNames.indexOf('THEIR_WORK.md') < 0"`.
- **Commits follow the branch.** Run `drive click sectionTab --text Commits`, `drive wait "root.commitCount > 0"` and `drive shot branch-commits`.

## Gotchas

- `treeCount > 0` proves nothing here. It was already true for the previous branch.
- `master` is listed three times. `click --text master` takes the topmost, so choose with `--nth` and check `root.repoBranch`, which carries the peer's id.
- The arrow keys and Enter cannot be sent through the inspector. Report that entry point as not driven. `radicle-ui/tests/tst_branch_grouping.qml` and `tst_branch_switch.qml` test the picker itself.
- `branch-reset` needs two repositories and the seed profile has one. Drive it in Explore, or report it as not driven.
