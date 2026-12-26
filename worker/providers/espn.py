"""Off-thread ESPN provider with parallel 5-day slate fetching and rich situation data.

Exposes already-fetched ESPN fields discarded in v1.5:
- MLB situation: onFirst/onSecond/onThird, balls/strikes/outs, pitcher, batter,
  inningHalf, lastPlayText, homeWinProb/awayWinProb
- NFL situation: down, distance, yardLine, downDistanceText, possessionTeamId,
  possessionText, isRedZone, homeTimeouts, awayTimeouts, lastPlayText,
  homeWinProb/awayWinProb
- NBA/NHL quarter/period linescores, broadcasts, game leaders, standings, news
"""

from __future__ import annotations

import concurrent.futures
import json
import re
import urllib.parse
from collections.abc import Callable
from datetime import datetime, timedelta, timezone
from typing import Any

from worker.http_pool import KeepAliveHTTPSPool
from worker.memo import TimedCache
from worker.security import DATA_HOSTS, FETCH_HARD_MAX_BYTES

ESPN_SPORTS = {
    "nba": ("basketball/nba", "NBA"),
    "nfl": ("football/nfl", "NFL"),
    "mlb": ("baseball/mlb", "MLB"),
    "nhl": ("hockey/nhl", "NHL"),
    "ncaaf": ("football/college-football", "NCAA Football"),
    "ncaam": ("basketball/mens-college-basketball", "NCAA Men's Basketball"),
    "ncaaw": ("basketball/womens-college-basketball", "NCAA Women's Basketball"),
    "ncaab": ("baseball/college-baseball", "NCAA Baseball"),
    "ncaas": ("baseball/college-softball", "NCAA Softball"),
    "ncaah": ("hockey/mens-college-hockey", "NCAA Men's Hockey"),
}
# College sports share rules and situation data with a pro sport.
COLLEGE_FAMILY = {"ncaaf": "nfl", "ncaam": "nba", "ncaaw": "nba", "ncaab": "mlb", "ncaas": "mlb", "ncaah": "nhl"}
# ESPN lists only featured games unless a division is requested:
# 80 is all of FBS football, 50 is all of Division I basketball.
COLLEGE_GROUPS = {"ncaaf": "80", "ncaam": "50", "ncaaw": "50"}

# A busy college day is about 1.7 MB and college basketball standings are over 6 MB.
PRO_MAX_BYTES = 2 * 1024 * 1024
COLLEGE_MAX_BYTES = FETCH_HARD_MAX_BYTES

# Only yesterday and today (UTC) can hold live games, so the rest is reused.
DISTANT_DAY_TTL = 600.0
STANDINGS_TTL = 300.0
COLLEGE_STANDINGS_TTL = 1800.0
NEWS_TTL = 900.0


def family_of(sport_code: str) -> str:
    return COLLEGE_FAMILY.get(sport_code, sport_code)


def scoreboard_url(sport_code: str, day: str) -> str:
    path = ESPN_SPORTS[sport_code][0]
    url = f"https://site.api.espn.com/apis/site/v2/sports/{path}/scoreboard?dates={day}"
    if sport_code not in COLLEGE_FAMILY:
        return url + "&limit=50"
    group = COLLEGE_GROUPS.get(sport_code)
    return url + "&limit=1000" + (f"&groups={group}" if group else "")


def sport_page(sport_code: str) -> str:
    return "https://www.espn.com/" + ESPN_SPORTS[sport_code][0].split("/")[1]


def _as_dict(v: Any) -> dict[str, Any]:
    return v if isinstance(v, dict) else {}


def _as_list(v: Any) -> list[Any]:
    return v if isinstance(v, list) else []


def _to_int(v: Any, default: int = 0) -> int:
    try:
        return int(v)
    except (TypeError, ValueError):
        return default


def _to_float(v: Any, default: float = -1.0) -> float:
    try:
        return float(v)
    except (TypeError, ValueError):
        return default


def _trusted_espn_url(url: Any) -> str:
    s = str(url or "").strip()
    if not s:
        return ""
    parsed = urllib.parse.urlsplit(s)
    host = (parsed.hostname or "").lower()
    if parsed.scheme == "https" and (host == "espn.com" or host.endswith(".espn.com")):
        return s
    return ""


def _parse_broadcast(comp: dict[str, Any]) -> str:
    broadcasts = _as_list(comp.get("broadcasts"))
    for market in ("national", None):
        for b_raw in broadcasts:
            b = _as_dict(b_raw)
            if not b:
                continue
            if market is not None and b.get("market") != market:
                continue
            names = _as_list(b.get("names"))
            if names:
                return str(names[0])
    return ""


def _parse_leaders(comp: dict[str, Any]) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for cat_raw in _as_list(comp.get("leaders"))[:4]:
        cat = _as_dict(cat_raw)
        top_list = _as_list(cat.get("leaders"))
        if not top_list:
            continue
        top = _as_dict(top_list[0])
        athlete = _as_dict(top.get("athlete"))
        out.append(
            {
                "category": str(cat.get("shortDisplayName") or cat.get("abbreviation") or cat.get("displayName") or ""),
                "player": str(athlete.get("shortName") or athlete.get("displayName") or athlete.get("fullName") or "Player"),
                "displayValue": str(top.get("displayValue") or top.get("value") or ""),
                "headshot": str(athlete.get("headshot") or ""),
            }
        )
    return out


def _parse_situation(comp: dict[str, Any], sport_code: str, status: str) -> dict[str, Any] | None:
    sit = _as_dict(comp.get("situation"))
    if not sit:
        return None
    last_play = _as_dict(sit.get("lastPlay"))
    prob = _as_dict(last_play.get("probability"))
    home_wp = _to_float(prob.get("homeWinPercentage"), -1.0)
    away_wp = _to_float(prob.get("awayWinPercentage"), -1.0)
    if 0.0 <= home_wp <= 1.0:
        home_wp = round(home_wp * 100.0, 1)
    if 0.0 <= away_wp <= 1.0:
        away_wp = round(away_wp * 100.0, 1)
    if home_wp >= 0 and away_wp < 0:
        away_wp = round(100.0 - home_wp, 1)

    family = family_of(sport_code)
    if family == "mlb":
        pitcher_obj = _as_dict(sit.get("pitcher"))
        batter_obj = _as_dict(sit.get("batter"))
        p_ath = _as_dict(pitcher_obj.get("athlete"))
        b_ath = _as_dict(batter_obj.get("athlete"))
        return {
            "sport": sport_code,
            "onFirst": bool(sit.get("onFirst")),
            "onSecond": bool(sit.get("onSecond")),
            "onThird": bool(sit.get("onThird")),
            "balls": _to_int(sit.get("balls"), 0),
            "strikes": _to_int(sit.get("strikes"), 0),
            "outs": _to_int(sit.get("outs"), 0),
            "pitcher": str(p_ath.get("shortName") or p_ath.get("displayName") or ""),
            "pitcherSummary": str(pitcher_obj.get("summary") or ""),
            "batter": str(b_ath.get("shortName") or b_ath.get("displayName") or ""),
            "batterSummary": str(batter_obj.get("summary") or ""),
            "lastPlayText": str(last_play.get("text") or ""),
            "homeWinProb": home_wp,
            "awayWinProb": away_wp,
        }

    if family == "nfl":
        return {
            "sport": sport_code,
            "down": _to_int(sit.get("down"), 0),
            "distance": _to_int(sit.get("distance"), 0),
            "yardLine": _to_int(sit.get("yardLine"), 50),
            "downDistanceText": str(sit.get("shortDownDistanceText") or sit.get("downDistanceText") or ""),
            "possessionTeamId": str(sit.get("possession") or ""),
            "possessionText": str(sit.get("possessionText") or ""),
            "isRedZone": bool(sit.get("isRedZone")),
            "homeTimeouts": _to_int(sit.get("homeTimeouts"), 3),
            "awayTimeouts": _to_int(sit.get("awayTimeouts"), 3),
            "lastPlayText": str(last_play.get("text") or ""),
            "homeWinProb": home_wp,
            "awayWinProb": away_wp,
        }

    if status == "live" and (last_play.get("text") or home_wp >= 0):
        return {
            "sport": sport_code,
            "lastPlayText": str(last_play.get("text") or ""),
            "homeWinProb": home_wp,
            "awayWinProb": away_wp,
        }
    return None


def parse_scoreboard(
    raw: bytes | str, sport_code: str, default_league: str
) -> tuple[list[dict[str, Any]], dict[str, str], dict[str, list[dict[str, Any]]]]:
    try:
        data = json.loads(raw.decode("utf-8", errors="replace") if isinstance(raw, bytes) else raw)
    except (json.JSONDecodeError, TypeError):
        return [], {}, {}
    if not isinstance(data, dict):
        return [], {}, {}

    events = _as_list(data.get("events"))
    leagues = _as_list(data.get("leagues"))
    college = sport_code in COLLEGE_FAMILY
    league_title = default_league if college else str((_as_dict(leagues[0]).get("name") if leagues else "") or default_league)

    matches: list[dict[str, Any]] = []
    broadcasts: dict[str, str] = {}
    leaders: dict[str, list[dict[str, Any]]] = {}

    for e_raw in events:
        e = _as_dict(e_raw)
        if not e:
            continue
        comps = _as_list(e.get("competitions"))
        comp = _as_dict(comps[0]) if comps else {}
        competitors = _as_list(comp.get("competitors"))

        home: dict[str, Any] = {"id": "", "name": "Home", "shortName": "Home", "abbr": "", "record": "", "logo": ""}
        away: dict[str, Any] = {"id": "", "name": "Away", "shortName": "Away", "abbr": "", "record": "", "logo": ""}
        home_score = away_score = 0
        home_lines: list[int | None] = []
        away_lines: list[int | None] = []

        for item_raw in competitors:
            item = _as_dict(item_raw)
            if not item:
                continue
            team = _as_dict(item.get("team"))
            recs = _as_list(item.get("records"))
            rec = str(_as_dict(recs[0]).get("summary") or "") if recs else ""
            logos = _as_list(team.get("logos"))
            logo = str(team.get("logo") or (_as_dict(logos[0]).get("href") if logos else "") or "")
            t_obj = {
                "id": str(team.get("id") or ""),
                "name": str(team.get("displayName") or team.get("name") or "Team"),
                "shortName": str(team.get("shortDisplayName") or team.get("name") or team.get("abbreviation") or "Team"),
                "abbr": str(team.get("abbreviation") or ""),
                "record": rec,
                "logo": logo,
            }
            lines = [
                int(ls["value"]) if isinstance(ls, dict) and isinstance(ls.get("value"), (int, float)) else None
                for ls in _as_list(item.get("linescores"))
            ]
            if item.get("homeAway") == "home":
                home = t_obj
                home_score = _to_int(item.get("score"), 0)
                home_lines = lines
            elif item.get("homeAway") == "away":
                away = t_obj
                away_score = _to_int(item.get("score"), 0)
                away_lines = lines

        st = _as_dict(e.get("status"))
        st_type = _as_dict(st.get("type"))
        state_str = str(st_type.get("state") or "pre").lower()
        status_name = str(st_type.get("name") or "").upper()
        if "CANCEL" in status_name or "POSTPON" in status_name:
            status = "cancelled"
        elif "SUSPEND" in status_name or "DELAY" in status_name:
            status = "live" if state_str == "in" else "upcoming"
        elif state_str == "in":
            status = "live"
        elif state_str == "post":
            status = "finished"
        else:
            status = "upcoming"

        mid = str(e.get("id") or "")
        bc = _parse_broadcast(comp)
        if mid and bc:
            broadcasts[mid] = bc
        ldr = _parse_leaders(comp)
        if mid and ldr:
            leaders[mid] = ldr

        situation = _parse_situation(comp, sport_code, status)
        venue = _as_dict(comp.get("venue"))
        season = _as_dict(comp.get("season"))
        # Bowl and tournament names arrive as an event note.
        notes = [_as_dict(n) for n in _as_list(comp.get("notes"))]
        note = next((str(n.get("headline")) for n in notes if n.get("headline")), "") if college else ""
        links = [_as_dict(link) for link in _as_list(e.get("links"))]
        game_page = next((u for u in (_trusted_espn_url(link.get("href")) for link in links) if u), "")
        m_obj: dict[str, Any] = {
            "id": mid,
            "sport": sport_code,
            "leagueId": sport_code,
            "leagueName": league_title,
            "venue": str(venue.get("fullName") or ""),
            "round": note or str(season.get("slug") or ""),
            "home": home,
            "away": away,
            "status": status,
            "homeScore": home_score,
            "awayScore": away_score,
            "scoreText": f"{home_score}\u2013{away_score}" if status in {"live", "finished"} else "",
            "linescores": {"home": home_lines, "away": away_lines},
            "statusReason": str(st_type.get("shortDetail") or ""),
            "liveTime": str(st_type.get("shortDetail") or st.get("displayClock") or "LIVE") if status == "live" else "",
            "time": str(e.get("date") or ""),
            "pageUrl": game_page or sport_page(sport_code),
        }
        if bc:
            m_obj["broadcast"] = bc
        if situation:
            m_obj["situation"] = situation
        matches.append(m_obj)

    return matches, broadcasts, leaders


def _standings_groups(data: dict[str, Any], college: bool) -> list[tuple[str, list[Any]]]:
    """Return (name, entries) per table. Colleges may nest divisions in a conference."""
    out: list[tuple[str, list[Any]]] = []

    def collect(group: dict[str, Any], parent: str, fallback: str) -> None:
        name = (f"{parent} \u00b7 " if parent else "") + str(group.get("name") or fallback)
        entries = _as_list(_as_dict(group.get("standings")).get("entries"))
        children = _as_list(group.get("children"))
        if entries or not college:
            out.append((name, entries))
        else:
            for idx, child in enumerate(children):
                collect(_as_dict(child), name, f"Group {idx + 1}")

    for g_idx, group_raw in enumerate(_as_list(data.get("children"))):
        if _as_dict(group_raw):
            collect(_as_dict(group_raw), "", f"Group {g_idx + 1}")
    return out


def parse_standings(raw: bytes | str, sport_code: str) -> dict[str, list[dict[str, Any]]]:
    try:
        data = json.loads(raw.decode("utf-8", errors="replace") if isinstance(raw, bytes) else raw)
    except (json.JSONDecodeError, TypeError):
        return {}
    if not isinstance(data, dict):
        return {}
    result: dict[str, list[dict[str, Any]]] = {}
    college = sport_code in COLLEGE_FAMILY
    for group_name, entries in _standings_groups(data, college):
        seeded = not college
        rows: list[dict[str, Any]] = []
        for e_idx, entry_raw in enumerate(entries):
            entry = _as_dict(entry_raw)
            if not entry:
                continue
            team = _as_dict(entry.get("team"))
            stat_map: dict[str, dict[str, Any]] = {
                str(s.get("name")): s
                for s in _as_list(entry.get("stats"))
                if isinstance(s, dict)
                and s.get("name")
                # Colleges repeat every stat for home, away and conference games
                # under a prefixed type; only unprefixed ones are season totals.
                and not (college and "_" in str(s.get("type") or ""))
            }
            conf_record = next(
                (
                    str(s.get("displayValue") or "")
                    for s in _as_list(entry.get("stats"))
                    if isinstance(s, dict) and s.get("type") == "vsconf"
                ),
                "",
            )
            wins = _to_int(_as_dict(stat_map.get("wins")).get("displayValue") or _as_dict(stat_map.get("wins")).get("value"))
            losses = _to_int(_as_dict(stat_map.get("losses")).get("displayValue") or _as_dict(stat_map.get("losses")).get("value"))
            ties = _to_int(
                _as_dict(stat_map.get("ties")).get("displayValue")
                or _as_dict(stat_map.get("otLosses")).get("displayValue")
                or _as_dict(stat_map.get("ties")).get("value")
            )
            if college:
                # Some college feeds leave out losses and only give the record.
                record = re.fullmatch(
                    r"(\d+)-(\d+)(?:-(\d+))?", str(_as_dict(stat_map.get("overall")).get("displayValue") or "")
                )
                if record:
                    wins, losses, ties = (int(part or 0) for part in record.groups())
            played = wins + losses + ties
            pts = (
                _as_dict(stat_map.get("pts")).get("displayValue")
                or _as_dict(stat_map.get("points")).get("displayValue")
                or _as_dict(stat_map.get("winPercent")).get("displayValue")
                or f"{wins}W"
            )
            diff = (
                _as_dict(stat_map.get("pointDifferential")).get("displayValue")
                or _as_dict(stat_map.get("runDifferential")).get("displayValue")
                or _as_dict(stat_map.get("pointsDiff")).get("displayValue")
                or _as_dict(stat_map.get("differential")).get("displayValue")
                or "-"
            )
            pct = _as_dict(stat_map.get("winPercent")).get("displayValue") or (
                f"{(wins + ties * 0.5) / played:.3f}" if played > 0 else ".000"
            )
            gb_entry = _as_dict(stat_map.get("gamesBehind"))
            gb = str(gb_entry.get("displayValue") if gb_entry.get("displayValue") is not None else gb_entry.get("value", "\u2013"))
            seed = _to_int(_as_dict(stat_map.get("playoffSeed")).get("displayValue"), e_idx + 1)
            seeded = seeded or seed > 0
            logos = _as_list(team.get("logos"))
            logo = str((_as_dict(logos[0]).get("href") if logos else "") or team.get("logo") or "")
            zone = ""
            if (
                (sport_code == "nfl" and seed <= 7)
                or (sport_code == "nhl" and seed <= 8)
                or (sport_code == "mlb" and seed <= 6)
            ):
                zone = "europe"
            elif sport_code == "nba":
                zone = "europe" if seed <= 6 else ("playin" if seed <= 10 else "")
            rows.append(
                {
                    "pos": str(seed),
                    "id": str(team.get("id") or ""),
                    "name": str(team.get("displayName") or team.get("name") or "Team"),
                    "shortName": str(team.get("shortDisplayName") or team.get("name") or team.get("abbreviation") or "Team"),
                    "abbr": str(team.get("abbreviation") or ""),
                    "logo": logo,
                    "played": played,
                    "wins": wins,
                    "draws": ties,
                    "losses": losses,
                    "gd": str(diff),
                    "pct": str(pct).removeprefix("0"),
                    "gb": gb,
                    "pts": str(pts),
                    "zone": zone,
                    **({"conf": conf_record} if conf_record else {}),
                }
            )
        if seeded:
            rows.sort(key=lambda r: _to_int(r["pos"], 99))
        else:
            # ESPN does not rank these college tables, so rank by winning record.
            rows.sort(key=lambda r: (-_to_float(r["pct"], 0.0), -r["wins"], r["name"]))
            for rank, row in enumerate(rows, 1):
                row["pos"] = str(rank)
        result[group_name] = rows
    return result


def parse_news(raw: bytes | str) -> list[dict[str, Any]]:
    try:
        data = json.loads(raw.decode("utf-8", errors="replace") if isinstance(raw, bytes) else raw)
    except (json.JSONDecodeError, TypeError):
        return []
    if not isinstance(data, dict):
        return []
    out: list[dict[str, Any]] = []
    for a_raw in _as_list(data.get("articles"))[:5]:
        a = _as_dict(a_raw)
        if not a.get("headline"):
            continue
        link = _as_dict(_as_dict(a.get("links")).get("web")).get("href") or ""
        imgs = _as_list(a.get("images"))
        out.append(
            {
                "headline": str(a.get("headline") or "").strip(),
                "description": str(a.get("description") or "").strip(),
                "published": str(a.get("published") or ""),
                "url": _trusted_espn_url(link),
                "image": str(_as_dict(imgs[0]).get("url") or "") if imgs else "",
            }
        )
    return out


def fetch_espn_round(
    pool: KeepAliveHTTPSPool,
    executor: concurrent.futures.Executor,
    *,
    sport_code: str,
    include_news: bool = True,
    memo: TimedCache | None = None,
    force: bool = False,
) -> dict[str, Any]:
    """Fetch 5-day ESPN slate + standings + news in parallel over keep-alive HTTPS.

    Raises OSError when no day could be read. "failedDays" lists the days that
    failed, so the caller can keep what it already had for them. A failed
    standings or news request is reported as None.
    """
    espn_path, default_league = ESPN_SPORTS[sport_code]
    college = sport_code in COLLEGE_FAMILY
    max_bytes = COLLEGE_MAX_BYTES if college else PRO_MAX_BYTES
    now = datetime.now(timezone.utc)

    def load(url: str, ttl: float, limit: int, parse: Callable[[bytes], Any]) -> Any:
        """Return the parsed response, or None if it could not be fetched."""
        if memo is not None and ttl > 0 and not force:
            cached = memo.get(url, ttl)
            if cached is not None:
                return cached
        try:
            _, _, raw = pool.get(url, allowed_hosts=DATA_HOSTS, max_bytes=limit, timeout=10.0)
            json.loads(raw)
            value = parse(raw)
        except Exception:
            return None
        if memo is not None and ttl > 0:
            memo.put(url, value)
        return value

    day_futs = {}
    for offset in (-2, -1, 0, 1, 2):
        day = (now + timedelta(days=offset)).strftime("%Y%m%d")
        ttl = 0.0 if offset in (-1, 0) else DISTANT_DAY_TTL
        day_futs[day] = executor.submit(
            load, scoreboard_url(sport_code, day), ttl, max_bytes,
            lambda raw: parse_scoreboard(raw, sport_code, default_league),
        )
    st_fut = executor.submit(
        load, f"https://site.api.espn.com/apis/v2/sports/{espn_path}/standings",
        COLLEGE_STANDINGS_TTL if college else STANDINGS_TTL, max_bytes,
        lambda raw: parse_standings(raw, sport_code),
    )
    nw_fut = executor.submit(
        load, f"https://site.api.espn.com/apis/site/v2/sports/{espn_path}/news?limit=5",
        NEWS_TTL, 1024 * 1024, parse_news,
    ) if include_news else None

    by_id: dict[str, dict[str, Any]] = {}
    broadcasts: dict[str, str] = {}
    leaders: dict[str, list[dict[str, Any]]] = {}
    failed_days: list[str] = []

    for day, fut in day_futs.items():
        result = fut.result()
        if result is None:
            failed_days.append(day)
            continue
        day_matches, day_bc, day_ldr = result
        for m in day_matches:
            if m["id"]:
                by_id[m["id"]] = m
        broadcasts.update(day_bc)
        leaders.update(day_ldr)

    standings = st_fut.result()
    news = nw_fut.result() if nw_fut else None
    if len(failed_days) == len(day_futs):
        raise OSError("ESPN scores unavailable")

    return {
        "sport": sport_code,
        "matches": sorted(by_id.values(), key=lambda x: str(x.get("time") or "")),
        "standings": standings,
        "broadcasts": broadcasts,
        "leaders": leaders,
        "news": news,
        "failedDays": failed_days,
    }
