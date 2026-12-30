# Comment and open issues

On their own node, with a signing key available, the user comments on an issue or opens a new one. Both are signed and stored in local Radicle storage. Where a write could not succeed, the box and the button are not offered.

## Sub-features

- `write-comment` posts a comment and shows it in the reloaded thread.
- `write-issue` creates an issue and opens it.
- `write-empty` keeps the submit button disabled while the draft is empty.
- `write-not-offered` hides both controls in Explore and without a signing key.

## How to get to it (user POV)

- In Local, open a repository, then the `Issues` tab, then an issue. The comment box is at the bottom.
- In Local, open a repository, then the `Issues` tab, and choose `New issue`.

## Driving it with drive.mjs

Preconditions:

- Baseline with `--seeded`, Local mode, the seeded repository open. `drive state root.canWrite` prints `true`.
- `drive cobs` prints one issue with 2 stored changes.

- **Open the thread.** Run `drive click sectionTab --text Issues`, `drive wait "root.issueCount === 1"`, `drive click issueRow` and `drive wait "root.threadCommentCount === 1"`.
- **Empty draft.** Run `drive click commentSubmit`. It fails with `"commentSubmit" is disabled`, which is the expected result.
- **Comment.** Run `drive click commentField`, `drive type "A comment from verification"`, `drive shot draft`, `drive click commentSubmit` and `drive wait "root.threadCommentCount === 2"`. The field is empty again.
- **Stored.** Run `drive cobs`. The issue now has 3 stored changes.
- **Open an issue.** Run `drive click threadBackButton`, `drive click newIssueButton`, `drive wait root.newIssueOpen`, `drive click newIssueTitle`, `drive type "An issue from verification"`, `drive click newIssueDescription`, `drive type "Its description"` and `drive click newIssueSubmit`.
- **It opens by itself.** Run `drive wait "root.newIssueOpen === false && root.openThread !== '' && root.threadCommentCount === 1"`, then `drive shot issue-created`. The picture shows the new title and description.
- **Stored.** Run `drive cobs`. It lists a second issue. Then run `drive click threadBackButton` and `drive wait "root.issueCount === 2"`.
- **Proof.** Keep the `draft` and `issue-created` shots, a shot of the thread with both comments, and the `cobs` lines in `transcript.log`.

## Gotchas

- `Saved locally, not yet announced` under the box is correct. The seeded profile has no running node to announce to.
- `root.composerVisible` can be true while no thread is open. Trust the shot, or `drive list`.
- Radicle has no delete for a comment or issue. Drive this only against the `--seeded` profile.
