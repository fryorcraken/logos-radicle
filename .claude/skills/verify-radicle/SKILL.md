---
name: verify-radicle
description: Drive the Radicle app (the radicle and radicle_ui Basecamp modules) in a real, isolated Basecamp, with mouse clicks, key presses and screenshots. Use after changing QML, the C++ core or the Rust FFI, to prove a feature works for a user, or to reproduce a UI bug.
---

# Verify Radicle

The app is a QML view inside Logos Basecamp, a Qt desktop shell. `drive.mjs`
launches the pinned Basecamp headless with the modules built from this tree,
keeps it open, and drives it through Basecamp's QML inspector.

Use this to explore a change and to collect proof. It does not replace the
sitometres specs, which are the CI regression layer (`docs/e2e.md`).

Run every command from the repository root, as one plain call:

```
node .claude/skills/verify-radicle/drive.mjs <command>
```

Below, `drive` stands for `node .claude/skills/verify-radicle/drive.mjs`. Linux
only. The driver needs Node 22, `git` and `cargo`, and no npm package.

## Launch

1. Build Basecamp and `lgpm` once per machine and per pin in `scaffold.toml`
   (`[repos.basecamp]`, `[repos.lgpm]`), to the out-links `result-basecamp` and
   `result-lgpm`. The commands, and the two-process form for a machine with
   16 GB or less, are in step 1 of `docs/e2e.md`.
2. Build the modules after every source change:

   ```
   lgs basecamp build --variant lgx
   ```

   A Claude cloud session can fail here on `radicle_ui` with `HTTP error 403`
   from `api.github.com`, because Nix cannot resolve the `logos-module-builder`
   tag there. The core module is built by then. Build the view with the commit
   that `radicle/flake.lock` records for that tag:

   ```
   nix build ./radicle-ui#lgx --no-write-lock-file --override-input logos-module-builder github:logos-co/logos-module-builder/<rev> --override-input radicle path:<absolute path of radicle/> -o result-ui
   ```

   Then link the `.lgx` in `result-ui/` as
   `.scaffold/basecamp/lgx/02-radicle_ui.lgx`.

3. Start:

   ```
   drive start --seeded
   ```

   It installs the built modules with `lgpm`, by running
   `radicle-ui/tests/stage-e2e-modules.sh`, because Basecamp 0.4 refuses modules
   that are only unpacked. It returns when Radicle is open and `root.ready` is
   true. `--seeded` builds a throwaway profile with a signable key, one
   repository, one issue and two peers' branches. Without the flag, Local mode
   finds no profile, which is what a first-run user has.

Each run gets its own home, Basecamp user dir, Radicle profile and port. Add
`--run NAME` to every command to drive two instances side by side. The driver
removes `RAD_*`, `SSH_*` and `XDG_*` from the app's environment, so your own
`~/.radicle` and ssh-agent are out of its reach. Never drive a Basecamp that
this driver did not start.

A change to the source reaches the app only through step 2, then `drive stop`
and `drive start`.

## Doctor

```
drive doctor
```

It changes nothing in the app. It exits 1 and names the check that failed: the process, the port's
owner, whether the staged modules are the latest build, whether Basecamp
accepted their variant, whether the view is ready, and QML errors. Run it first
when anything looks wrong, then `drive log 200`. It compares the modules with
the last build, not with your source, so rebuild if you edited since.

## Drive

| Command | What it does |
|---|---|
| `drive list` | names every control on screen, top to bottom |
| `drive click NAME` | real mouse click, by `objectName`. `--nth N` counts visible matches from 0, `--text T` filters by label |
| `drive click --text "LABEL"` | the same for a label with no `objectName`, matched in full |
| `drive type "TEXT"` | real key presses into the focused field. Click the field first. Fails if the text did not arrive |
| `drive enter` | submits the focused field |
| `drive reveal NAME` | scrolls a row into view |
| `drive wait "EXPR" [SECS]` | waits until a QML expression on the app's `root` is true |
| `drive state ["EXPR"]` | prints the app's state, or one expression |

`click` refuses a control that is hidden, disabled, scrolled away or covered by a
panel. The inspector alone would report success for those.

Two commands stand in for input the inspector cannot send: `enter` for the Enter
key and `reveal` for the mouse wheel. Arrow keys, Tab, Escape, the clipboard and
window resizing are out of reach. Cover those with a component test
(`radicle-ui/tests/tst_*.qml`).

The properties you can read are the `root` aliases in
`radicle-ui/src/qml/Main.qml`. Use `state` and `wait` to observe. Never use them
to assign a property or call a function in place of a user's action.

Pick the feature's recipe from [`features/README.md`](features/README.md) and
drive every entry point it lists that your change can affect.

## Evidence

```
drive shot before-comment
drive cobs
```

`shot` writes a PNG and the app's state under the same label. `cobs` reads the
issues in the seeded storage with `git`, without going through the app.
Everything is in `tmp/verify-radicle/<run>/evidence/`, beside `transcript.log`
(every command and its result) and `basecamp.log`. The next `start` of the same
run name clears that folder, so copy out what you want to keep.

A proof has all of these:

- A shot before the action and one after it. Open both images. The state can
  say a panel is up while the picture shows it covered.
- The action made with `click` and `type`.
- For a write, `drive cobs` before and after. The app showing a comment is not
  evidence that it was stored.
- `root.navError` equal to `''`, and a passing `drive doctor` at the end.

Report a step you could not run with the command and the reason. Never report it
as verified through another path.

## Cleanup

```
drive stop
```

Run it after every attempt, failed ones included. It stops only processes that
carry this run's user dir, deletes the run's scratch and its `/tmp/vr-*` socket
directory, and keeps `evidence/`.
