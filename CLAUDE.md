# Tokenglass

macOS menu bar app that reads Claude Code and Codex logs and shows token usage. Swift 6, SwiftPM.

## Done means green

Run `scripts/verify.sh` before you call a change done. It builds every target with warnings as errors, runs the tests and checks the rules below. Do not work around a failure; fix its cause. For UI changes, also run the app (`scripts/app.sh`) and look at the change; verify does not see the UI.

## Layout

- `Sources/TokenglassCore`: parsing, storage (GRDB) and every report. No UI imports. New logic goes here, with a test.
- `Sources/Tokenglass`: AppKit/SwiftUI only; it shows what Core computes.
- `Tests/TokenglassCoreTests`: Swift Testing. Use `Sandbox` and synthetic logs; never real usage data.

## Product rules

- Scope is Claude Code and Codex logs on this Mac and on computers the user adds (read over SSH): no claude.ai or API usage. Depth over breadth: a new idea adds one line to an existing page, or nothing; it does not open a new tab.
- One selection (`UsageSource`) applies to the panel, window, menu bar and notch. Tokens, dollars, projects and hours add up; the five-hour window, limit warnings, cache heat, turns and add-ons are Claude's alone and must never include Codex steps.
- Codex usage comes only from `token_usage_record`. Its `token_count` lines also appear in imported copies of Claude Code sessions and would count them twice.
- Codex rows carry the `codex:` prefix on chat and key instead of a new column, so history files keep their schema.
- No third-party logos in the app, the repo or screenshots: Anthropic and OpenAI require permission and forbid altering them. Tools are shown with neutral symbols and their names.
- Every UI string is English, including day names and number formats.
- Tokens lead; the dollar figure beside them is an API-equivalent estimate, and the UI says so.
- Never change the user's Claude Code settings (statusline, config files).
- Other computers are only read: install, write and change nothing there, and keep no copy of their logs. A slow or unreachable one must never hold up the local scan.
- To check a screen without clicking, render it with `--snapshot` (flags in `TokenglassApp.swift`) against a copy of the store, and compare with the previous build's image.

## Data

The app reads only `~/.claude`, `~/.claude.json`, the session logs and titles in `~/.codex`, and folders the user picks; on computers the user adds, only the session logs and Codex titles. During development set `TOKENGLASS_DIR` to a scratch folder so the real store is never touched.
