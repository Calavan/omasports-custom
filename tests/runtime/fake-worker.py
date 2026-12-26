"""Scripted stand-in for the worker. No network, no files outside its own folder."""
import json
import os
import sys

LOG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "requests.log")
STATE = {
    "sport": "ncaaf", "enabledSports": ["nfl", "nba", "football", "ncaaf"], "reducedMotion": True,
    "nba": {"teamIds": ["24"]}, "football": {"teamIds": ["9825"]}, "ncaaf": {"teamIds": ["251"]},
}
rounds = {}
offline = False


def game(gid, sport, home, away, score):
    return {"id": gid, "sport": sport, "status": "live", "time": "2026-12-26T18:00:00Z", "liveTime": "5:00 - 2nd",
            "home": {"id": home, "name": "Texas A&M"}, "away": {"id": away, "name": "Away"},
            "homeScore": score, "awayScore": 0, "scoreText": f"{score}\u20130"}


def reply(req_id, ok=True, data=None):
    print(json.dumps({"id": req_id, "ok": ok, "data": data or {}}), flush=True)


print(json.dumps({"event": "ready"}), flush=True)
for line in sys.stdin:
    req = json.loads(line)
    with open(LOG, "a", encoding="utf-8") as log:
        log.write(line)
    op = req["op"]
    if op == "state-read":
        reply(req["id"], data={"data": json.dumps(STATE)})
    elif op == "fetch-sport" and offline:
        reply(req["id"], ok=False)
    elif op == "fetch-sport":
        sport = req["sport"]
        rounds[sport] = rounds.get(sport, 0) + 1
        score = 7 * (rounds[sport] - 1)
        matches = [game(f"{sport}-followed", sport, STATE.get(sport, {}).get("teamIds", ["0"])[0], "9", score)]
        if sport == "ncaaf":
            matches.insert(0, game("ncaaf-other", sport, "1", "2", score))
        reply(req["id"], data={"sport": sport, "matches": matches, "news": [{"headline": "x"}], "standings": {
            "Big 12 Conference": [{"id": "2641"}], "Southeastern Conference": [{"id": "251"}]} if sport == "ncaaf" else {}})
    elif op == "crash":
        os._exit(1)
    elif op == "offline":
        offline = True
        reply(req["id"])
    elif op == "shutdown":
        break
    else:
        reply(req["id"])
