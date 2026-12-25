# Tokenglass

macOS menu bar app that shows token usage from Claude Code and Codex logs. Swift 6, SwiftPM. To run it or render snapshots, see [docs/development.md](docs/development.md).

## Done means green

- Run `scripts/verify.sh` before you call a change done. Fix the cause of a failure; do not work around it.
- For UI changes, also look at the running app or a snapshot. Verify does not see the UI.

## Code

- Logic goes in `Sources/TokenglassCore`, with a test and no UI imports. `Sources/Tokenglass` only shows what Core computes.
- No `try!`, `@unchecked` or `nonisolated(unsafe)` in `Sources` (enforced by `scripts/verify.sh`).
- Test with `Sandbox` and synthetic logs, never real usage data.
- Set `TOKENGLASS_DIR` to a scratch folder when you run the app, so the real store is never touched.
- Write new code in English: names, comments and test names. Older code is partly Turkish; do not translate it in unrelated changes.
- Use Conventional Commits for commits and PR titles: `feat:`, `fix:`, `chore:`.

## Product

- Scope is Claude Code and Codex logs on this Mac and computers the user adds, not claude.ai or API usage. Do not add tabs: a new idea adds one line to an existing page, or nothing.
- The choice of tool (`UsageSource`) applies to the panel, window, menu bar and notch. Tokens, dollars, projects and hours add up. The five-hour window, limit warnings, cache heat, turns and add-ons are Claude-only and never include Codex steps.
- Count Codex usage only from `token_usage_record`. `token_count` also appears in imported Claude Code sessions and would count them twice.
- Codex rows carry a `codex:` prefix on chat and key, not a new column, so history files keep their schema.
- Tokens lead. Dollars are an API-equivalent estimate, and the UI says so.
- UI text is English, including day names and number formats. No third-party logos anywhere; use neutral symbols and names.
- Never change the user's Claude Code settings or logs. Other computers are read-only: install and change nothing there, keep no copy of their logs, and never let a slow one hold up the local scan.
- Read only what Privacy in the README lists, never project folders: macOS would ask the user for permission.
- If you change what is read or stored, update Privacy in the README.
