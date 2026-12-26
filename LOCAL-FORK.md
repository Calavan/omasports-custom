# OmaSports Custom (`calavan.omasports`)

A personal copy of [Miguel's OmaSports](https://github.com/27mfp/miguel.omasports), restarted from its
2.0.0 release (branch `custom-2.0`). The earlier copy, 1.6.1, is kept on branch `custom-1.6`.

## What differs from 2.0

- **College sports:** football, men's and women's basketball, baseball, softball, men's hockey, with every
  school, conference tables, and all games (ESPN's default list is cut to 25-50).
- **Sport bar:** Matchday, then PRO and COLLEGE groups. One click, no dropdowns. College moves to a second
  row when needed. Settings switches sports on or off; a switched-off sport keeps its teams.
- **Team search** in Settings, and dates on games that are not today.
- **Fixed from 2.0:** score alerts never fired; five or more followed sports hung the worker; only the sport
  on screen was updated; only six soccer teams were loaded; going offline erased scores; some settings were
  lost on restart; closing the panel did not pause updates; ESPN logos were rejected; the diagnostic copy failed; the bar icon was invisible;
  the worker could stay running after a shell restart.

## Files it uses

| Path | Holds |
| --- | --- |
| `~/.config/omarchy/calavan.omasports.json` | Favorites and settings |
| `~/.config/omarchy/sports-favorites-calavan.omasports.json` | The 1.6 favorites: read once at first start, never written |
| `~/.cache/omarchy-calavan-omasports/` | Scores and logos; safe to delete |

## Install or update the installed copy

```bash
node tests/run-all.mjs --quick
node install-local.mjs
omarchy restart shell
```

The installer moves the installed copy to `~/.local/share/omasports-custom/previous-<date>` first.

## Go back

```bash
node install-local.mjs --restore ~/.local/share/omasports-custom/previous-<date>
omarchy restart shell
```

The last 1.6 copy is `~/.local/share/omasports-custom/previous-<date>`. 1.6 reads its own untouched favorites file, so nothing has to be converted.

## Test

```bash
node tests/run-all.mjs --quick --runtime                         # about 10 seconds, nothing on screen
node tests/ui-session.mjs -- node tests/interaction.mjs          # private, invisible screen
node tests/ui-session.mjs -- node tests/visual.mjs --sport=all --tab=all
```

After an intended look change, view the pictures in `test-artifacts/`, then add `--update-goldens`.

## Take a new upstream release

`git fetch origin`, read its changes, then merge the release tag into
`custom-2.0` and run every test above before installing.
