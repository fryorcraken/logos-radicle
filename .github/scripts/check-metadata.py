#!/usr/bin/env python3
"""Check both modules' metadata.json, alone and against each other.

Run from the repository root: `python3 .github/scripts/check-metadata.py`.
"""

import json
import sys


def problems_in(path, meta):
    missing = [key for key in ("name", "version", "type", "main") if key not in meta]
    if missing:
        yield f"{path}: missing {', '.join(missing)}"
        return
    # `name` is used as a C identifier by the generated glue.
    name = meta["name"]
    if not name.isidentifier():
        yield f"{path}: name '{name}' is not a valid C identifier"
    # Basecamp resolves a core module's entry point as <name>_plugin.
    if meta["type"] == "core" and meta["main"] != f"{name}_plugin":
        yield f"{path}: main must be '{name}_plugin', got '{meta['main']}'"
    # Basecamp silently skips a ui_qml plugin with no `view`: the app appears in
    # the sidebar and clicking it does nothing.
    if meta["type"] == "ui_qml":
        for key in ("view", "icon"):
            if not meta.get(key):
                yield f"{path}: ui_qml requires '{key}'"


def problems_between(core, ui):
    if core["name"] not in ui.get("dependencies", []):
        yield f"radicle-ui must declare '{core['name']}' in dependencies"
    # The two ship as a pair from one tag, and the catalog references them by
    # version, so a bump that touches only one publishes a mismatched pair.
    if core["version"] != ui["version"]:
        yield (
            f"module versions disagree: radicle {core['version']} vs "
            f"radicle_ui {ui['version']}, bump both"
        )


def main():
    paths = ("radicle/metadata.json", "radicle-ui/metadata.json")
    metas = []
    for path in paths:
        with open(path, encoding="utf-8") as fh:
            metas.append(json.load(fh))
    problems = [p for path, meta in zip(paths, metas) for p in problems_in(path, meta)]
    problems = problems or list(problems_between(*metas))
    if problems:
        sys.exit("\n".join(problems))
    print(f"ok: {metas[1]['name']} depends on {metas[0]['name']}, both at {metas[0]['version']}")


if __name__ == "__main__":
    main()
