# Browse a repository

The user picks where to read from, opens a repository, and reads its files, commits, issues and patches. Explore reads a public seed over HTTPS. Local reads the Radicle profile on this machine.

## Sub-features

- `browse-mode` switches between Explore, Local and Embedded.
- `browse-search` filters the seed's repositories by name.
- `browse-seed` changes which seed Explore reads.
- `browse-files` walks folders and opens a file.
- `browse-commits` lists commits and opens one for its diff.
- `browse-threads` lists issues and patches, filters them and opens a discussion.
- `browse-no-profile` says why Local is empty when there is no profile.

## How to get to it (user POV)

- Choose `Explore`, `Local` or `Embedded` in the header.
- Choose `Settings` in the header, then one of the three mode cards.
- Choose a repository row, then the `Source`, `Commits`, `Issues` or `Patches` tab.
- In Explore, type in `Search repositories` and press Enter.
- In Explore, edit the seed in the box beside the modes and press Enter, or pick one from its arrow.

## Driving it with drive.mjs

Preconditions:

- Baseline, started with `--seeded`.

- **Local mode, from the header.** Run `drive click sourceToggle_local`, then `drive wait "root.localAvailable && root.repoCount === 1"`. The header shows the profile's DID.
- **Open a repository.** In Local, run `drive click repoRow`, then `drive wait "root.navView === 'repo' && root.treeCount > 0"`.
- **Open a file.** Run `drive click fileRow --text README.md`, then `drive wait "root.selectedFile === 'README.md' && root.fileBodyLength > 0"`. A shot shows its text.
- **Walk a folder.** Run `drive click fileRow --text src`, then `drive wait "root.treePath === 'src'"`. Return with `drive click fileUpRow`.
- **Open a commit.** Run `drive click sectionTab --text Commits`, `drive wait "root.commitCount > 0"`, `drive click commitRow` and `drive wait "root.openCommit !== ''"`. A shot shows the diff. Return with `drive click commitBackButton`.
- **Open an issue.** Run `drive click sectionTab --text Issues`, `drive wait "root.issueCount > 0"`, `drive click issueRow` and `drive wait "root.threadCommentCount > 0"`. Return with `drive click threadBackButton`, because an open thread hides the tabs.
- **Filter patches.** Run `drive click sectionTab --text Patches`, then `drive click filterChip --text merged` and `drive wait "root.patchStatus === 'merged'"`. The seeded repository has no patches, so the list says `No patches`.
- **Mode, from Settings.** Run `drive click settingsToggle`, `drive wait root.settingsShown`, `drive click modePick_embedded` and `drive wait "root.mode === 'embedded'"`. Close with `drive click settingsBackButton`.
- **Explore and search.** From a fresh start, run `drive wait "root.repoCount > 0" 60`. Then `drive click --text "Search repositories"`, `drive type heartwood`, `drive enter` and `drive wait "root.navBusy === false && root.repoCount > 0" 60`. `drive shot search` shows only repositories that match.
- **Change seed.** Run `drive click seedPicker`, which puts the cursor at the end of the current seed's name. Type a suffix, such as `drive type .invalid`, then `drive enter`. A seed that does not answer is refused with an error in the status strip.
- **No profile.** Run `drive start --run bare` without `--seeded`, `drive click sourceToggle_local --run bare` and `drive wait "root.mode === 'local'" --run bare`. `root.localAvailable` is false and `root.navError` names the home it looked in.

## Gotchas

- `localAvailable`, `canWrite` and the DID describe the mode in force. All are false or empty in Explore, whatever profile exists.
- Settings loads the mode once and does not follow later changes. On a first run it marks Local while the app is in Explore, and clicking the marked card does nothing. Issue #62 has the wrong default. Choose Local from the header.
- Search returns the unfiltered list while `listRepos` in `radicle/src/seed_client.cpp` sends `/repos?query=`, which the seed ignores. Its search is `/repos/search?q=`. Report the step as failed. The `wait` passes either way, so read the shot.
- The rows a public seed returns change. Assert that rows arrived, not which ones.
- The module answers one call at a time. After a slow seed request, the next call waits behind it.
- `drive enter` emits the field's `accepted` signal, because the inspector cannot send the Enter key.
- Choosing a seed from the box's arrow is not covered: the arrow has no name to click. Report it as not driven.
