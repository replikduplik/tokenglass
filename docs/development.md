# Development

## Running the app

```sh
scripts/app.sh
TOKENGLASS_DIR=/path/to/scratch .build/Tokenglass.app/Contents/MacOS/Tokenglass
```

`TOKENGLASS_DIR` moves only the store. The app still reads your real logs and any computers you added; for images you will share, set `CLAUDE_CONFIG_DIR` and `CODEX_HOME` to folders with synthetic logs.

To check parsing without the UI, `swift run tokenglass-probe <store.sqlite> [log folder]` scans logs into that store and prints the totals.

## Snapshots

`--snapshot` renders a screen to a PNG and exits. Compare it with one from the previous build.

```sh
TOKENGLASS_DIR=/path/to/scratch .build/Tokenglass.app/Contents/MacOS/Tokenglass \
  --snapshot out.png 2026-12-24T12:00:00Z Week --window --source codex
```

The time and tab are optional, but a tab needs a time before it.

| Option | Effect |
| --- | --- |
| `--window` | Large window instead of the panel |
| `--source claude\|codex` | One tool instead of both |
| `--theme neonCoast` | Neon Coast theme |
| `--month <n>` | The month `n` months back |
| `--week <n>` | Large window: week `n`, where 0 is the first recorded |
| `--day <day>` | Large window: day of the month |
| `--whole-day` | Large window: whole day on Today |
| `--resume`, `--addons` | Large window: resume or add-ons view on Why |
| `--update <version>`, `--news <version>` | Panel: update notice or what's new line |
| `--limit invite\|low:<n>\|<dollars per 1%>` | Panel: limit card |
