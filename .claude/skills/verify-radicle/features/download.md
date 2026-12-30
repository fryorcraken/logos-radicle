# Download for faster browsing

In Explore, one button fetches everything the seed has for a repository, so that later browsing needs no round trips. Its label is its whole interface.

## Sub-features

- `download-start` turns `Download All` into a percentage.
- `download-cancel` stops on a second click and returns to `Download All`.
- `download-done` ends on `Re-sync`.
- `download-update` shows `Update` when the branch has moved since the download.

## How to get to it (user POV)

- In Explore, open a repository and choose `Download All` in its header.

## Driving it with drive.mjs

Preconditions:

- Baseline, and `https://seed.radicle.xyz` reachable: `drive wait "root.repoCount > 0" 60` passes.
- A repository open: `drive click repoRow` and `drive wait "root.navView === 'repo' && root.treeCount > 0" 60`.

- **Start.** Run `drive shot before-download`, `drive click syncButton` and `drive wait "root.syncing && /^[0-9]+%$/.test(root.syncLabel)"`.
- **Cancel.** Run `drive click syncButton` while it is running, then `drive wait "!root.syncing && root.syncLabel === 'Download All'" 5`. `drive state root.syncedOnce` prints `false`.
- **Finish.** Run `drive click syncButton`, then `drive wait "root.syncedOnce && root.syncLabel === 'Re-sync'" 300` and `drive shot downloaded`.
- **No error.** `drive state root.navError` prints `""`.

## Gotchas

- With the seed out of reach there is no repository to open, so none of this can run. Report it as not driven.
- Local mode has no download button. Everything is already on disk.
- A small repository finishes before the cancel click lands. Use `drive click repoRow --text heartwood` to cancel, and `--text radicle-job` to finish.
- `Update` needs the branch to move on the seed, which you cannot cause. `radicle-ui/tests/ui/sync.yaml` covers it by setting an old commit, which is not a user action.
