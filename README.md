<div align="center">
  <img src="icon.png" alt="OmaSports icon" width="96" height="96">
  <h1>OmaSports</h1>
  <p><strong>The Broadcast Command Center — live scores, fixtures, and standings for Omarchy.</strong></p>
  <p>
    <a href="https://github.com/basecamp/omarchy">Omarchy</a> ·
    <a href="#install">Install</a> ·
    <a href="#getting-started">Get started</a> ·
    <a href="#configuration">Configure</a> ·
    <a href="#development">Development</a>
  </p>
  <p>
    <img src="https://img.shields.io/badge/version-2.0.0-38bdf8" alt="Version 2.0.0">
    <img src="https://img.shields.io/badge/platform-Linux-f59e0b" alt="Linux">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-22c55e" alt="MIT license"></a>
  </p>
</div>

> **This is a fork** (`calavan.omasports`) of [Miguel's OmaSports 2.0](https://github.com/27mfp/miguel.omasports).
> It adds six college sports, a one-click sport bar, team search and fixes.
> [LOCAL-FORK.md](LOCAL-FORK.md) lists what differs.

<p align="center">
  <img src="docs/screenshots/schedule.png" alt="Schedule view with a live soccer match" width="48%">
  <img src="docs/screenshots/settings.png" alt="Settings view with sport switches and team search" width="48%">
</p>
<p align="center"><sub>Shown with sample data.</sub></p>

## Overview

OmaSports v2.0 is a native Omarchy bar plugin (`kinds: ["service", "bar-widget"]`) built for instant, zero-clutter sports tracking across **soccer, Formula 1, NBA, NFL, MLB, NHL, and college football, basketball, baseball, softball and hockey** — with zero accounts, zero API keys, and zero external Python packages.

A single persistent Python stdlib NDJSON worker (`worker/omasports_worker.py`) backed by a local SQLite WAL cache (`~/.cache/omarchy-calavan-omasports/cache.sqlite`) powers a singleton `Service.qml`, stateless multi-monitor `BarWidget.qml`, lazy `Panel.qml`, floating `MatchdayHud`, and fuzzy `CommandPalette`.

## Features

- **Unified `★ Matchday` Feed** — Aggregate live, today, upcoming, and finished games for all your followed teams and drivers across all sports in one deduplicated feed (the last 3 days and the next 14).
- **Sport-Native GPU Visuals (`Shape.CurveRenderer`)** — Zero color emojis anywhere in the UI:
  - **Football (`PitchStage`)**: 0'–45'–90' timeline ribbon with exact goal/card ticks, amber VAR check banner, `Overview` (All/1H/2H stats & scorers), `Momentum & xG` (mirrored pressure wave + half-pitch xG shotmap), and `Lineup` formation view.
  - **Formula 1 (`CircuitMap`)**: 24+ vector circuit outlines (`assets/SportsAtlas.js`), live free ESPN F1 P1–P22 running order tower with 3px constructor livery bars, weekend session timetable (`FP1`–`RACE`), and post-session OpenF1 tire strategy stint bars (`S/M/H/I/W`).
  - **MLB (`DiamondWidget`)**: 82×82 vector baseball diamond with occupied 1st/2nd/3rd base highlights, B-S-O pip rows, pitcher/batter strip, inning linescore, and win-probability tug-of-war bar.
  - **NFL (`DriveBar`)**: 100-yard field strip with line of scrimmage, 1st-down marker, Red Zone highlight wash, home/away timeout pips, and win probability.
  - **NBA & NHL**: Quarter/period linescores and top game leaders.
- **Instant SQLite WAL & Persistent Stdlib Worker** — Zero steady-state subprocess spawns, keep-alive HTTPS connection pooling, sub-millisecond SWR sport switches, and indexed crest cache scanning (`~1.1 ms` for 151 cached PNG crests).
- **Resilient Heraldic Shields & Vector Flags** — Validated local PNG crest cache with GPU `Shape.CurveRenderer` Heraldic Shield cold-cache fallbacks (`TeamCrest.qml`) and crisp geometric 4:3 vector flags (`assets/FlagPaths.js` + `FlagBadge.qml`).
- **Multi-Surface & Vertical Bar Support** — Cross-sport rotating bar ticker (`ARS 1-0 CPA · 25'`, `VER P1 L42`, `BOS 4-4 ▲7th`), vertical-bar stacked 2-line score pill, non-focus-stealing floating **Matchday HUD** (`H`) with multi-game carousel, and fuzzy **Command Palette** (`/`).
- **Smart Time-Window Spoiler Vault & `.ics` Calendar Export** — Manual anti-spoiler shield (`S`) plus configurable time-window auto-hiding (`4h`/`8h`/`12h`/`24h`), per-match reveal, and atomic RFC 5545 `.ics` export.
- **Proportional Standings & Theme Adaptivity** — `GridLayout` standings tables with left-rail zone stripes, 3px F1 constructor liveries, 5-dot football form strips, tabular numerals (`tnum`), Dark/Light palette adaptivity, and `Style.reduceMotion` support.

See [the changelog](CHANGELOG.md) for full `2.0.0` release notes and [RUNNING.md](RUNNING.md) for local checkout instructions.

## Supported sports

| Sport | Coverage | Provider(s) |
| --- | --- | --- |
| Football | 100+ leagues & cups, live timelines, momentum, xG shotmaps, lineups, standings | [FotMob](https://www.fotmob.com/) |
| Formula 1 | Live running order & sessions, full calendar, driver/constructor standings, post-session tire stints | [ESPN F1](https://www.espn.com/) · [Jolpica](https://api.jolpi.ca/ergast/f1/) · [OpenF1](https://openf1.org/) |
| NBA | Live games, quarter linescores, leaders, conference standings, news | [ESPN](https://www.espn.com/) |
| NFL | Live 100-yd drive state, Red Zone, timeouts, win probability, AFC/NFC standings | [ESPN](https://www.espn.com/) |
| MLB | Live diamond bases, B-S-O count, linescores, win probability, AL/NL standings | [ESPN](https://www.espn.com/) |
| NHL | Live games, period linescores, Eastern/Western Conference standings | [ESPN](https://www.espn.com/) |
| College | Football, men's and women's basketball, baseball, softball, men's hockey: games, conferences, news | [ESPN](https://www.espn.com/) |

Provider data is public and may change, be rate-limited, or be temporarily unavailable. OmaSports requires no credentials and runs with **0 marketplace capabilities**.

## Install

You need [Omarchy](https://omarchy.org) 4.5 or newer. In a terminal, run:

```bash
omarchy plugin add https://github.com/Calavan/omasports-custom --enable
```

Omarchy asks you to confirm, then where on the bar to put it. No account or API key is needed.
Plugins run as ordinary code inside the Omarchy shell, so read the source first if you are unsure.

**Update:**

```bash
omarchy plugin update calavan.omasports
omarchy restart shell
```

**Remove:**

```bash
omarchy plugin remove calavan.omasports
```

Your settings stay in `~/.config/omarchy/calavan.omasports.json` and cached scores in
`~/.cache/omarchy-calavan-omasports/`. Delete both for a clean slate.

This fork has its own ID and settings, separate from the original `miguel.omasports`. If you have both,
turn the original off with `omarchy plugin disable miguel.omasports` to avoid duplicate alerts.

## Getting started

1. **Open it.** Click the sports icon on the bar.
2. **Choose your sports.** Click the gear, then switch sports on or off under Pro Sports and College Sports.
3. **Follow teams.** Pick a sport at the top, click the gear, and search under Followed Teams. Click a team to
   follow it, and again to stop. For soccer, choose your leagues there too.
4. **Open ★ Matchday.** It gathers every followed team's games from all sports: live first, then the next 14 days,
   then results from the last 3 days.

When a followed team plays, its live score appears on the bar. Click a game for details.

**Don't want spoilers?** Press `s` or click the eye to hide scores, or have Settings hide recent results
automatically.

**Something wrong?** Press `r` to refresh, then try `omarchy restart shell`. If it persists,
[open an issue](https://github.com/Calavan/omasports-custom/issues) and include the text from
**Settings → Copy diagnostic info**.

## Configuration

The Settings view controls followed teams/drivers, football leagues, Smart Spoiler Window (`Manual` / `4h` / `8h` / `12h` / `24h`), anti-spoiler shield, bar ticker, background polling, notifications, reduced motion, optional BYO OpenF1 token, and sanitized diagnostics (`Copy diagnostic info`).

Manifest settings exposed in Omarchy bar configuration:

| Setting | Type | Default | Description |
| --- | --- | --- | --- |
| `showBarTicker` | `boolean` | `true` | Displays the live score of your followed team or driver on the status bar. |
| `backgroundUpdates` | `boolean` | `true` | Keeps live scores, alerts, and the Matchday HUD updated while the panel is closed. |
| `panelPosition` | `enum` | `auto` | Panel placement relative to the bar widget (`auto`, `icon`, `center`). |
| `autoShowHudOnLive` | `boolean` | `false` | Automatically show the floating Matchday HUD when a followed team or driver is live. |
| `hudPosition` | `enum` | `top-right` | Corner or edge where the Matchday HUD floats (`top-right`, `bottom-right`, `top-center`). |
| `spoilerWindowHours` | `number` | `0` | Automatically hide scores for matches started within the last N hours (`0` = manual only). |
| `reduceMotion` | `boolean` | `false` | Disable live dot pulses and transition animations (also honors Hyprland animations toggle). |
| `openf1TokenEnabled` | `boolean` | `false` | Optional opt-in BYO OpenF1 bearer token for live stint telemetry (post-session stints are free). |

Local user files (created atomically with descriptor-relative `openat` + `O_NOFOLLOW`):

```text
~/.config/omarchy/calavan.omasports.json     # user preferences & followed teams
~/.cache/omarchy-calavan-omasports/cache.sqlite     # SQLite WAL snapshot & crest index
~/.cache/omarchy-calavan-omasports/logos/           # validated PNG team crests
~/.cache/omarchy-calavan-omasports/exports/         # exported RFC 5545 .ics calendar files
```

## Keyboard and IPC

Inside the panel:

| Key | Action |
| --- | --- |
| `0` | Jump to `★ Matchday` unified feed |
| `1`–`9` | Jump to that sport in the bar, counting from the left |
| `[` / `]` | Cycle across Matchday and the sports you switched on |
| `j` / `k` or `↑` / `↓` | Move cursor through matches |
| `←` / `→` | Switch between Schedule, Live, Standings, and News |
| `Enter` | Expand/collapse focused match details |
| `/` | Open fuzzy Command Palette across your sports |
| `s` | Toggle Anti-Spoiler Shield |
| `h` | Toggle floating Matchday HUD |
| `r` | Refresh scores |
| `Esc` | Close palette / settings / panel |

Common `omarchy-shell` IPC commands:

```bash
omarchy-shell calavan.omasports toggle
omarchy-shell calavan.omasports matchday
omarchy-shell calavan.omasports palette
omarchy-shell calavan.omasports hud
omarchy-shell calavan.omasports sport f1
omarchy-shell calavan.omasports route standings
omarchy-shell calavan.omasports toggleSpoiler
omarchy-shell calavan.omasports exportIcs
omarchy-shell calavan.omasports refresh
```

## Requirements

- Omarchy 4.5+ with Quickshell (Qt 6.12+)
- Python 3 (`/usr/bin/python3`, standard library only — zero pip/system packages required)
- `xdg-open` for opening external `https://` match links
- `notify-send` for desktop notifications (optional)

## Development

Validate the plugin, run the fast local quality gate, and verify marketplace security compliance:

```bash
omarchy plugin validate .
npm run test:quick
npm run test:marketplace
```

Additional suites:

```bash
npm run test:worker                                       # persistent NDJSON worker & rich provider tests
node tests/ui-session.mjs -- node tests/capture-v2-screenshots.mjs --mode=dark
node tests/offline.mjs                                    # frozen provider payload regressions
node tests/live.mjs all                                   # live provider acceptance tests
/usr/lib/qt6/bin/qmllint *.qml views/*.qml components/*.qml
```

For local UI development with deterministic mock data:

```bash
OMASPORTS_MOCK=1 omarchy-launch-shell
```

See [DEVELOPMENT.md](DEVELOPMENT.md) and [CONTRIBUTING.md](CONTRIBUTING.md) for architecture details and contribution guidelines.

## Credits

OmaSports was created by [Miguel (@27mfp)](https://github.com/27mfp), and this copy is built on
the original project: [27mfp/miguel.omasports](https://github.com/27mfp/miguel.omasports). This fork, by
[Calavan](https://github.com/Calavan), adds college sports, the sport bar and the fixes listed in
[LOCAL-FORK.md](LOCAL-FORK.md). It is not the official release; report problems with this copy here, not to Miguel.

## License

OmaSports is distributed under the [MIT License](LICENSE).
