<div align="center">

<img src="assets/icon.png" width="128" height="128" alt="">

# Tokenglass

See your Claude Code and Codex usage from the macOS menu bar: how much, when, and why.

[![Latest release](https://img.shields.io/github/v/release/replikduplik/tokenglass?label=release)](https://github.com/replikduplik/tokenglass/releases/latest)
![macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-blue)
![Apple silicon](https://img.shields.io/badge/Apple%20silicon-arm64-blue)
[![MIT license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

</div>

![The five Tokenglass panels, shown with sample data](assets/screenshot.png)

Tokenglass reads the logs Claude Code and Codex already keep on your Mac. No account or API key needed, and no usage data leaves your Mac. It can also add up the usage of your [other computers](#your-other-computers).

## Install

```sh
brew install --cask replikduplik/tap/tokenglass
```

Or download the DMG from the [latest release](https://github.com/replikduplik/tokenglass/releases/latest), open it and drag Tokenglass to Applications.

Requires macOS 15 or later on an Apple silicon Mac. To start Tokenglass automatically, click the gear in the panel and choose **Open at Login**.

## What it shows

If you use both Claude Code and Codex, two buttons above the tabs choose what counts: one tool, or both added up. The choice applies everywhere, the menu bar included.

- **Today**: tokens and estimated cost so far, compared with your usual day, by project. Live sessions show how long their cache stays warm, cold ones what resuming would cost.
- **Week**: this week against last week, day by day.
- **Month**: a calendar of the month, your projects, which models the cost went to, and how the month compares with your plan's price.
- **Rhythm**: the hours you work, whether you hit a rate limit in Claude Code, how much of your Codex limit is used, how long Claude spent answering you, and a profile for your habits, like Double Shift or Night Owl.
- **Why**: what the cost went to: cache reads, new context or output, and what the MCP servers, plugins and skills your sessions load cost just by being there. It also shows the week's most expensive message.
- **Limit warnings**: enter your five-hour % and reset time from Claude's Settings once. When your pace would fill the limit before it resets, the panel tells you when, and a notification tells you once per window.
- **Your history stays**: Claude Code deletes old logs, by default after 30 days. Tokenglass keeps its own record on your Mac, so you can look back at months whose logs are gone.

Each tab opens a larger page with the details. Hover a number to learn more about it. To choose what the menu bar shows, click the gear and choose **Menu Bar**. There you can also move your numbers to a strip below the camera notch, pick which ones it shows, and let it alert you when a session is about to cool or your limit would fill.

| Today against yesterday, by project | What you worked on each day | What a session spent its tokens on |
| --- | --- | --- |
| ![Two glasses comparing yesterday and today by project](assets/window-today.png) | ![A calendar of the month with the projects and sessions of the selected day](assets/window-month.png) | ![The most expensive sessions of the week and how the context of one grew](assets/window-why.png) |

## Your other computers

If you also use Claude Code or Codex on another Mac or a Linux machine, click the gear and choose **Other Computers**, then **Add Computer…**. Enter the address you use with `ssh`. Its usage is added to yours everywhere, and Today and Week show how much ran on each computer.

- SSH has to work without a password: `ssh user@host` in Terminal should connect without asking anything. Ports and other options belong in `~/.ssh/config`.
- Nothing is installed or changed on the other computer. Tokenglass checks it about once a minute and reads only what's new. The first time reads every log there and can take a few minutes.
- When it's off or out of reach, what was read stays, and the rest is added when it's back. The menu shows when it was last read.
- Limit warnings and the Codex limit expect the same accounts on every computer. After the first read, Tokenglass asks for your limit % again, since it was learned without the other computer.
- Removing a computer stops reading it. Its usage stays in your history.

Add-ons are shown for this Mac only.

## Themes

Tokenglass comes with two looks: the default and **Neon Coast**. To switch, click the gear and choose **Theme**. Neon Coast also gives your usage its own label in the menu bar.

<img src="assets/neon-coast.png" width="200" alt="The Neon Coast theme: the menu bar label and the Today panel over a neon sunset, shown with sample data">

## Backing up and moving to a new Mac

To save your history to a file, click the gear and choose **Export History…**. To add it on another Mac, choose **Import History…** there. Importing keeps what is already there, and nothing is counted twice. It cannot be undone. Settings are not included. A file with Codex usage needs Tokenglass 1.2 or later.

Usage imported from another Mac counts as usage on this Mac. Imports do not keep two Macs in sync; to follow another computer, [add it](#your-other-computers) instead.

## Updating and uninstalling

Tokenglass tells you when a new version is available, however you installed it. To check now, click the gear and choose **Check for Updates…**. Changes are listed in the [changelog](CHANGELOG.md).

To uninstall, quit Tokenglass and move it to the Trash, or with Homebrew:

```sh
brew uninstall --cask tokenglass
```

Your usage history stays on your Mac. To move it and your settings to the Trash as well, add `--zap`. Tokenglass cannot rebuild the days whose logs Claude Code has already deleted.

## Questions

**Are the dollar amounts my bill?**
No. They estimate what the same usage would cost on the API. On a subscription they are not what you pay.

**Why is some usage not included in the dollar amounts?**
Prices are built in. Usage with an unknown price, such as a newer model or fast mode, counts toward tokens but not dollars.

**Why are the numbers higher than in other tools, like ccusage?**
Claude Code makes some calls it does not log step by step, but includes them in its own session totals. Most are a short call at the end of a turn that reads the whole conversation again; the rest are titles written by Haiku and `/compact` summaries. Tokenglass adds the difference, spread over the turns of that session. The logged steps match ccusage token for token; over two weeks of real use the unlogged calls added about 9% to the cost. The total is written when a session closes, so a session that is still open can read low until then.

**Does it count claude.ai?**
No. Only Claude Code and Codex logs on this Mac and the computers you add are counted, not conversations on claude.ai or sessions in Claude Cowork.

**How is Codex counted?**
From the usage Codex records for every step, at OpenAI's API prices. Older Codex versions that don't write that record are not counted, and neither are Claude Code sessions imported into Codex, since they already count as Claude Code. Codex's own approval reviewer has no published price, so its tokens count but add no dollars. Fast mode is priced like standard. Live and cold sessions, add-ons and limit warnings are for Claude Code only.

**Does it count Claude Code on my other computers?**
Yes, once you [add them](#your-other-computers). Sessions you run over SSH from the Claude desktop app are counted even without that: the app keeps a copy of their logs on this Mac. Both use the name of the SSH connection in the app, and a session found in both places counts once.

**How accurate are the five-hour windows?**
They start at your first message, rounded down to ten minutes, which matched Claude's own reset times so far. Use on claude.ai is not seen, so a window it started is missed.

**How do limit warnings work?**
Claude Code's logs don't include your limit %. You enter it once with the reset time, and Tokenglass pairs it with what the current window has cost to learn what 1% means for you. The reset time matters because usage outside Claude Code, like claude.ai, can start Claude's five-hour window earlier than the logs show. If your plan changes, or the reset time Tokenglass shows differs from Claude's, choose **Enter Limit % and Reset Again** from the gear. To turn warnings off, choose **Limit Warnings**.

**Where is my usage?**
If none is found in `~/.claude/projects`, for example because you set `CLAUDE_CONFIG_DIR`, Tokenglass lets you choose another folder.

Found a problem? [Open an issue](https://github.com/replikduplik/tokenglass/issues).

## Privacy

Tokenglass reads the logs Claude Code writes to `~/.claude/projects` and never changes them. To name the computer an SSH session ran on, it also reads the Claude desktop app's session records and SSH connections in `~/Library/Application Support/Claude`, and uses only the session ID and the connection's name and address. To list the add-ons your sessions load, it reads `~/.claude.json` and the plugin and skill folders in `~/.claude`, never your project folders. From Codex it reads only the session logs and session titles in `~/.codex` (or `CODEX_HOME`). If no usage is found there, you can choose another folder.

On computers you add, it reads the same session logs over SSH, using the `ssh` that comes with macOS and your own keys. Their contents are read in memory; no log is copied to this Mac.

It stores, only on your Mac, in `~/Library/Application Support/Tokenglass`:

- token counts, times and model names
- project and log file paths
- session titles
- for sessions on other computers, the computer's name or address
- tool, MCP server, plugin and skill names, the size of tool results and whether they failed
- rate limit times

The limit % and reset time you enter, what 1% cost, and the addresses of the computers you add stay in Tokenglass's settings.

It does not store your conversations. An exported history file has the same data, without the log file paths. It goes only where you save it.

No usage data leaves your Mac. It connects to GitHub, to check for and download updates, and over SSH to the computers you add. There is no other network connection.

Tokenglass keeps its own history, so your numbers stay after Claude Code deletes old logs. To erase that history, quit Tokenglass and delete the folder above.

## Build from source

Requires Xcode with Swift 6.3 or later.

```sh
scripts/app.sh
open .build/Tokenglass.app
```

Local builds do not check for updates. Before you open a pull request, run `scripts/verify.sh`. See [Development](docs/development.md) for running it on test data and rendering snapshots.

## License

[MIT](LICENSE). Tokenglass uses [GRDB](https://github.com/groue/GRDB.swift) and [Sparkle](https://github.com/sparkle-project/Sparkle).

Tokenglass is an independent project, not affiliated with or endorsed by Anthropic or OpenAI.
