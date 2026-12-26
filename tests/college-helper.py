"""Python half of tests/college.test.mjs: parsing, polling and offline behaviour."""
import concurrent.futures
import json
import sys
import tempfile
import time
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import worker.cache as cache  # noqa: E402
import worker.security as security  # noqa: E402
from worker.providers import espn  # noqa: E402

FIXTURES = ROOT / "tests/fixtures"
COLLEGE = ["ncaaf", "ncaam", "ncaaw", "ncaab", "ncaas", "ncaah"]


def fixture(sport: str, kind: str) -> bytes:
    return (FIXTURES / f"espn-{sport}-{kind}.json").read_bytes()


def parsing() -> dict:
    out = {}
    for sport in COLLEGE:
        matches, _, _ = espn.parse_scoreboard(fixture(sport, "scoreboard"), sport, espn.ESPN_SPORTS[sport][1])
        out[sport] = {
            "matches": matches,
            "standings": espn.parse_standings(fixture(sport, "standings"), sport),
            "url": espn.scoreboard_url(sport, "20260307"),
        }
    out["liveFootball"] = espn.parse_scoreboard(
        (FIXTURES / "espn-ncaaf-live-scoreboard.json").read_bytes(), "ncaaf", "NCAA Football")[0]
    out["proUrl"] = espn.scoreboard_url("nba", "20260307")
    return out


def worker_rounds() -> dict:
    with tempfile.TemporaryDirectory() as home, \
            patch.object(security, "canonical_home", lambda: home), patch.object(cache, "canonical_home", lambda: home):
        from worker.omasports_worker import WorkerDaemon
        daemon = WorkerDaemon()
        calls: list[str] = []
        down: list[str] = []

        def get(url: str, **_: object) -> tuple:
            calls.append(url)
            time.sleep(0.02)
            if any(part in url for part in down):
                raise OSError("offline")
            if "/news" in url:
                return 200, {}, b'{"articles": [{"headline": "News"}]}'
            return 200, {}, fixture("ncaam", "standings" if "standings" in url else "scoreboard")

        out: dict = {}
        try:
            with patch.object(daemon._pool, "get", get):
                # One shared pool used to deadlock here: every thread held a
                # request that was waiting for a free thread.
                sports = [*COLLEGE, "nba", "nfl", "mlb", "nhl"]
                futures = [daemon._executor.submit(daemon._handle_fetch_matchday, {"sports": {s: {} for s in sports}})
                           for _ in range(12)]
                done, waiting = concurrent.futures.wait(futures, timeout=20)
                out["deadlocked"] = len(waiting)
                out["errors"] = [str(f.exception()) for f in done if f.exception()]

                first = daemon._handle_fetch_sport({"sport": "ncaam", "force": True})
                calls.clear()
                again = daemon._handle_fetch_sport({"sport": "ncaam"})
                out["repeatRequests"] = len(calls)
                out["sameMatches"] = first["matches"] == again["matches"]

                down[:] = ["standings", "dates="]
                daemon._espn_memo = type(daemon._espn_memo)()
                try:
                    daemon._handle_fetch_sport({"sport": "ncaam"})
                    out["offline"] = "no error"
                except OSError:
                    out["offline"] = "error"
                out["keptAfterOffline"] = len(daemon._cache.get_snapshot("ncaam")["matches"])

                down[:] = ["standings"]
                partial = daemon._handle_fetch_sport({"sport": "ncaam"})
                out["keptStandings"] = partial["standings"] == first["standings"] and bool(first["standings"])
        finally:
            daemon.close()
        return out


def legacy_state() -> dict:
    with tempfile.TemporaryDirectory() as home, patch.object(security, "canonical_home", lambda: home):
        folder = Path(home) / ".config/omarchy"
        folder.mkdir(parents=True)
        folder.chmod(0o700)
        (folder.parent).chmod(0o700)
        old = folder / "sports-favorites-calavan.omasports.json"
        old.write_text('{"sport":"nba","reducedMotion":true}')
        first = security.state_read_envelope()["data"]
        security.state_write_payload('{"sport":"nfl"}')
        return {"first": first, "second": security.state_read_envelope()["data"], "old": old.read_text()}


print(json.dumps({"parsing": parsing(), "worker": worker_rounds(), "legacy": legacy_state()}))
