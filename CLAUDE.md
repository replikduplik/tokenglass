# Tokenglass

macOS menu bar app that reads Claude Code logs and shows token usage. Swift 6, SwiftPM.

## Done means green

Run `scripts/verify.sh` before you call a change done. It builds every target with warnings as errors, runs the tests and checks the rules below. Do not work around a failure; fix its cause. For UI changes, also run the app (`scripts/app.sh`) and look at the change; verify does not see the UI.

## Layout

- `Sources/TokenglassCore`: parsing, storage (GRDB) and every report. No UI imports. New logic goes here, with a test.
- `Sources/Tokenglass`: AppKit/SwiftUI only; it shows what Core computes.
- `Tests/TokenglassCoreTests`: Swift Testing. Use `Sandbox` and synthetic logs; never real usage data.

## Product rules

- Scope is Claude Code logs only: no claude.ai, API or Codex usage. Depth over breadth: a new idea adds one line to an existing page, or nothing; it does not open a new tab.
- Every UI string is English, including day names and number formats.
- Tokens lead; the dollar figure beside them is an API-equivalent estimate, and the UI says so.
- Never change the user's Claude Code settings (statusline, config files).
- To check a screen without clicking, render it with `--snapshot` (flags in `TokenglassApp.swift`) against a copy of the store, and compare with the previous build's image.

## Data

The app reads only `~/.claude`, `~/.claude.json` and folders the user picks. During development set `TOKENGLASS_DIR` to a scratch folder so the real store is never touched.
