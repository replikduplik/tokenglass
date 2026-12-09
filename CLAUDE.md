# Tokenglass

macOS menu bar app that reads Claude Code logs and shows token usage. Swift 6, SwiftPM.

## Done means green

Run `scripts/verify.sh` before you call a change done. It builds every target with warnings as errors, runs the tests and checks the rules below. Do not work around a failure; fix its cause. For UI changes, also run the app (`scripts/app.sh`) and look at the change; verify does not see the UI.

## Layout

- `Sources/TokenglassCore`: parsing, storage (GRDB) and every report. No UI imports. New logic goes here, with a test.
- `Sources/Tokenglass`: AppKit/SwiftUI only; it shows what Core computes.
- `Tests/TokenglassCoreTests`: Swift Testing. Use `Sandbox` and synthetic logs; never real usage data.

## Data

The app reads only `~/.claude`, `~/.claude.json` and folders the user picks. During development set `TOKENGLASS_DIR` to a scratch folder so the real store is never touched.
