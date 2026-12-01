# Tokenglass

See your Claude Code usage from the macOS menu bar: how much, when, and why.

![The four Tokenglass panels, shown with sample data](assets/screenshot.png)

- **Today**: tokens and estimated cost so far, compared with your usual day, by project.
- **Week**: this week against last week, day by day.
- **Rhythm**: the hours you use Claude Code, and whether you hit a rate limit.
- **Why**: what the cost went to: cache reads, new context or Claude's output.

Each tab opens a larger page with the details.

| Today against yesterday, by project | What a session spent its tokens on |
| --- | --- |
| ![Two glasses comparing yesterday and today by project](assets/window-today.png) | ![The most expensive sessions of the week and how the context of one grew](assets/window-why.png) |

## Install

Requires macOS 15 or later on an Apple silicon Mac.

With [Homebrew](https://brew.sh):

```sh
brew install --cask replikduplik/tap/tokenglass
```

Or download the DMG from the [latest release](https://github.com/replikduplik/tokenglass/releases/latest), open it and drag Tokenglass to Applications.

To start it automatically, click the gear in the panel and choose **Open at Login**.

## About the numbers

- Dollar amounts estimate what the same usage would cost on the API. They are not your bill, and on a subscription they are not what you pay.
- Prices are built in. Usage with an unknown price counts toward tokens, but not dollars.
- Five-hour windows are estimates based on your activity.
- Only Claude Code on this Mac is counted. Conversations on claude.ai and sessions in Claude Cowork are not.

## Privacy

Tokenglass reads the logs Claude Code writes to `~/.claude/projects` and never changes them. If no usage is found there, you can choose another folder.

It stores, only on your Mac, in `~/Library/Application Support/Tokenglass`:

- token counts, times and model names
- project and log file paths
- session titles
- tool and MCP server names, the size of tool results and whether they failed
- rate limit times

It does not store your conversations. No usage data leaves your Mac. The only network connection is to GitHub, to check for and download updates.

Tokenglass keeps its own history, so your numbers stay after Claude Code deletes old logs. To erase that history, quit Tokenglass and delete the folder above.

## Build from source

Requires Xcode with Swift 6.3 or later.

```sh
scripts/app.sh
open .build/Tokenglass.app
```

Local builds do not check for updates. Run the tests with `swift test`.

## License

[MIT](LICENSE). Tokenglass uses [GRDB](https://github.com/groue/GRDB.swift) and [Sparkle](https://github.com/sparkle-project/Sparkle).

Tokenglass is an independent project, not affiliated with or endorsed by Anthropic.
