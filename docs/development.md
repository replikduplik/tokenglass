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
  --snapshot out.png 2026-12-24T12:00:00Z Week --pencere --kaynak codex
```

The time and tab are optional, but a tab needs a time before it. The options have Turkish names:

| Option | Effect |
| --- | --- |
| `--pencere` | Large window instead of the panel |
| `--kaynak claude\|codex` | One tool instead of both |
| `--tema neonCoast` | Neon Coast theme |
| `--ay <n>` | The month `n` months back |
| `--hafta <n>` | Large window: week `n`, where 0 is the first recorded |
| `--gun <day>` | Large window: day of the month |
| `--tum-gun` | Large window: whole day on Today |
| `--devam`, `--eklenti` | Large window: resume or add-ons view on Why |
| `--guncelleme <version>`, `--yenilik <version>` | Panel: update notice or what's new line |
| `--limit invite\|low:<n>\|<dollars per 1%>` | Panel: limit card |
