# Running OmaSports from source

Omarchy bar-widget plugin (Quickshell/QML + a pure-JS data engine). There is
no build step and no virtualenv: the shell loads the QML straight from the
plugin directory, and `secure_io.py` runs on the system `python3`.

## Install the working tree into the live bar

```bash
node install-local.mjs     # checks, backs up the installed copy, then replaces it
omarchy restart shell      # loads the new code
```

See [LOCAL-FORK.md](LOCAL-FORK.md) for going back to the previous copy.

Some development installations link the plugin directory to the checkout.
Check with:

```bash
ls -ld "$HOME/.config/omarchy/plugins/calavan.omasports"
readlink -f "$HOME/.config/omarchy/plugins/calavan.omasports"
```

If the plugin directory points to this checkout, skip `mkdir` and `cp`.
Validate the resolved checkout path and rescan plugins.
The plugin validator rejects a symlink passed as the plugin folder even
when its target validates successfully.

`rescanPlugins` unloads and remounts plugins, but component-cache clearing
is host/version dependent. On the tested host it still served previous QML;
`omarchy-restart-shell` was needed to load source changes. The visual suite
checks a source revision before capturing, so it refuses to test stale code.
Rescanning can close plugin panels, and restarting briefly redraws the bar.
`command cp -f` bypasses an interactive `cp` alias for copied installations.

Remove with `omarchy plugin remove calavan.omasports`.

## Poke it without opening the panel

```bash
omarchy-shell calavan.omasports getActiveSport
omarchy-shell calavan.omasports sport mlb      # football f1 nba nfl mlb nhl ncaaf ncaam ncaaw ncaab ncaas ncaah
omarchy-shell calavan.omasports refresh
omarchy-shell calavan.omasports route fixtures # opens the panel on that tab
```

Logs: `journalctl --user -f | grep omasports`.

## Tests

```bash
node tests/sportsmodel.test.mjs      # unit tests (pure JS)
node tests/offline.mjs               # frozen-payload goldens
node tests/live.mjs mlb              # real provider APIs (football|nba|nfl|mlb|nhl|f1|all)
```

CI runs the offline set listed in `.github/workflows/tests.yml`. Visual and
interaction tests use a headless monitor; see DEVELOPMENT.md before running them.

## Gotchas

- **ESPN rejects date ranges.** Since Sept 2026, `scoreboard?dates=YYYYMMDD-YYYYMMDD`
  returns HTTP 400 for every US sport. Fetch one `dates=YYYYMMDD` per day and merge
  (`Model.espnDateList` + `Model.mergeEspnScoreboardPayloads`).
- Probing ESPN by hand: use `curl --compressed` (responses are gzipped). A
  browser-like User-Agent gets an Akamai "Access Denied".
- Crests use only the validated local cache. A cold cache shows a monogram
  until the helper publishes the image; no remote Image fallback is used.
- Keep all `*.qml` files when copying an installation, including `PlainText.qml`.
- A one-time `computeStandingsRows is not a function` warning at shell
  startup is pre-existing and harmless.
