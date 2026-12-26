#!/usr/bin/env node
// College sports, sport selection and saved settings.
import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { readFileSync } from "node:fs"
import vm from "node:vm"
import { test } from "node:test"
import { fileURLToPath } from "node:url"
import { modelScript } from "./model-loader.mjs"

const Model = vm.createContext({ console })
vm.runInContext(modelScript(), Model)
function library(path) {
  const context = vm.createContext({})
  vm.runInContext(readFileSync(new URL(`../${path}`, import.meta.url), "utf8").replace(/^\.pragma library\s*/m, ""), context)
  return context
}
const Fmt = library("stores/Formatters.js")
const Policy = library("controllers/PanelPolicy.js")
const Atlas = library("assets/SportsAtlas.js")
const plain = value => JSON.parse(JSON.stringify(value))
const data = JSON.parse(execFileSync("/usr/bin/python3", ["-I", "-B", fileURLToPath(new URL("college-helper.py", import.meta.url))],
  { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }))
const COLLEGE = ["ncaaf", "ncaam", "ncaaw", "ncaab", "ncaas", "ncaah"]

for (const sport of COLLEGE) {
  test(`${sport}: real ESPN game and standings, school picker, sample round`, () => {
    const { matches, standings, url } = data.parsing[sport]
    assert.equal(matches.length, 1)
    assert.equal(matches[0].sport, sport)
    assert.ok(matches[0].home.id && matches[0].away.id)
    assert.match(Model.matchExternalUrl(matches[0]), /^https:\/\/www\.espn\.com\/(mens-|womens-)?college-/)
    const rows = Object.values(standings).flat()
    assert.ok(rows.length > 0)
    assert.ok(rows.every(r => r.id && r.name && r.zone === ""), "colleges must not get pro playoff markers")
    const teams = Model.teamOptionsForSport(sport, [])
    assert.ok(teams.length > 60)
    assert.equal(new Set(teams.map(t => t.value)).size, teams.length)
    assert.ok(teams.some(t => t.value === matches[0].home.id))
    const mock = Model.mockRound(sport)
    assert.ok(mock.matches.some(m => m.status === "live") && mock.matches.every(m => m.sport === sport))
    assert.ok(Object.keys(mock.standings).length > 0)
    assert.ok(Atlas.ICONS[sport] && Fmt.sportLabel(sport) !== "Sports")
    assert.ok(url.includes("limit=1000"), "ESPN's default limit hides most college games")
    if (sport === "ncaaf") assert.ok(url.includes("groups=80"))
    if (sport === "ncaam" || sport === "ncaaw") assert.ok(url.includes("groups=50"))
  })
}

test("Conference buttons use short, distinct names", () => {
  assert.deepEqual(["American Football Conference", "Sun Belt Conference · East", "Big 12 Conference", "NCAA Division I", "Eastern Conference"].map(n => Fmt.shortGroupName(n)),
    ["AFC", "Sun Belt East", "Big 12", "NCAA Division I", "Eastern"])
})

test("Pro requests are unchanged", () => assert.match(data.parsing.proUrl, /dates=20260307&limit=50$/))

test("College football live games carry the drive situation", () => {
  const live = data.parsing.liveFootball.filter(m => m.status === "live")
  assert.ok(live.length > 0)
  assert.ok(live.some(m => m.situation && "down" in m.situation && m.situation.sport === "ncaaf"))
})

test("Nested divisions stay separate, and season totals beat home/away splits", () => {
  const groups = data.parsing.ncaaf.standings
  assert.equal(Object.keys(groups).filter(k => k.startsWith("Sun Belt Conference · ")).length, 2)
  const payload = JSON.parse(readFileSync(new URL("fixtures/espn-ncaaf-standings.json", import.meta.url), "utf8"))
  for (const entry of payload.children[0].standings.entries) {
    const row = groups[payload.children[0].name].find(r => r.id === String(entry.team.id))
    const [wins, losses, ties = 0] = entry.stats.find(s => s.name === "overall").displayValue.split("-").map(Number)
    assert.deepEqual([row.wins, row.losses, row.draws, row.played], [wins, losses, ties, wins + losses + ties])
    assert.equal(row.gd, entry.stats.find(s => s.type === "pointdifferential").displayValue)
    assert.equal(row.conf, entry.stats.find(s => s.type === "vsconf").displayValue)
  }
})

test("Clocks: halves for men's basketball, quarters for women's", () => {
  const phase = (sport, liveTime) => Model.formatLiveClock({ sport, status: "live", liveTime }).phase
  assert.equal(phase("ncaam", "9:44 - 1st Half"), "1st Half")
  assert.equal(phase("ncaam", "9:44 - 2nd"), "2nd Half")
  assert.equal(phase("ncaam", "Halftime"), "Halftime")
  assert.equal(phase("ncaam", "2:44 - OT"), "Overtime")
  assert.equal(phase("ncaaw", "4:22 - 3rd"), "3rd Quarter")
  assert.equal(phase("ncaaf", "4:22 - 4th"), "4th Quarter")
  assert.equal(phase("ncaah", "4:22 - 2nd"), "2nd Period")
  assert.equal(phase("ncaas", "Top 5th"), "Top 5th")
  assert.equal(Fmt.matchProgressRatio({ sport: "nfl", status: "live", liveTime: "8:44 - 3rd" }), 0.75)
  assert.equal(Fmt.matchProgressRatio({ sport: "ncaam", status: "live", liveTime: "8:44 - 1st" }), 0.5)
})

test("Worker: no deadlock, little re-downloading, and scores survive an outage", () => {
  const w = data.worker
  assert.equal(w.deadlocked, 0)
  assert.deepEqual(w.errors, [])
  assert.equal(w.repeatRequests, 2, "a repeat poll should fetch only yesterday and today")
  assert.ok(w.sameMatches && w.keptStandings)
  assert.equal(w.offline, "error")
  assert.ok(w.keptAfterOffline > 0)
})

test("1.6 favorites are the starting point and are never written", () => {
  assert.equal(JSON.parse(data.legacy.first).sport, "nba")
  assert.equal(JSON.parse(data.legacy.second).sport, "nfl")
  assert.equal(data.legacy.old, '{"sport":"nba","reducedMotion":true}')
})

test("Every setting survives a save and reload", () => {
  const saved = {
    sport: "ncaaf", enabledSports: ["NCAAF", "nfl", "ncaaf", "unknown"], spoilerWindowHours: 8, showNewsWire: false,
    reduceMotion: true, openf1TokenEnabled: true, openf1Token: "t", broadcastUrls: { ESPN: "https://www.espn.com" },
    ncaaf: { teamIds: ["251"], standingsGroup: "Southeastern Conference" }, nba: { teamIds: ["24"] }
  }
  const state = plain(Model.parseState(JSON.stringify(saved)))
  assert.deepEqual(state.enabledSports, ["nfl", "ncaaf"])
  assert.deepEqual([state.sport, state.spoilerWindowHours, state.showNewsWire, state.reduceMotion, state.openf1Token],
    ["ncaaf", 8, false, true, "t"])
  assert.deepEqual(state.broadcastUrls, saved.broadcastUrls)
  assert.deepEqual(state.nba.teamIds, ["24"], "switched-off sports keep their teams")
  assert.equal(state.ncaaf.standingsGroup, "Southeastern Conference")
  assert.deepEqual(plain(Model.parseState(JSON.stringify(state))), state)
  const legacy = Model.parseState('{"sport":"nba","reducedMotion":true,"enabledSports":["ncaam"],"ncaam":{"standingsGroup":"America East Conference"}}')
  assert.deepEqual([legacy.sport, legacy.reduceMotion, legacy.ncaam.standingsGroup], ["ncaam", true, ""])
  assert.equal(Model.parseState("{}").enabledSports.length, 12)
  assert.equal(Model.normalizeEnabledSports(["unknown"]).length, 12)
})

test("Top bar lists only enabled sports, split into pro and college", () => {
  const state = { enabledSports: ["football", "nba", "ncaam", "ncaaf"], nhl: { teamIds: ["1"] }, nba: { teamIds: ["24"] } }
  assert.deepEqual(plain(Fmt.enabledSports(state, Fmt.PRO_SPORTS)), ["nba", "football"])
  assert.deepEqual(plain(Fmt.enabledSports(state, Fmt.COLLEGE_SPORTS)), ["ncaaf", "ncaam"])
  assert.deepEqual(plain(Fmt.followedSportsList(state)), ["nba"], "a switched-off sport must not be polled")
  assert.deepEqual(plain(Fmt.SPORT_ORDER).sort(), plain(Model.sports().map(s => s.value)).sort())
})

test("Schedule puts live and followed games first; Matchday keeps to a window", () => {
  const now = Date.parse("2026-12-26T18:00:00Z")
  const game = (id, status, days, home) => ({ id, sport: "ncaam", status, time: new Date(now + days * 86400000).toISOString(), home: { id: home }, away: { id: "0" } })
  const state = { ncaam: { teamIds: ["249"] } }
  const games = [game("old", "finished", -2, "1"), game("mine-done", "finished", -2, "249"), game("soon", "upcoming", 0.1, "1"),
    game("mine-next", "upcoming", 1, "249"), game("live", "live", 0, "1"), game("season-end", "upcoming", 60, "249")]
  assert.deepEqual(plain(Fmt.orderSchedule(games, state).map(m => m.id)), ["live", "mine-next", "season-end", "soon", "mine-done", "old"])
  assert.deepEqual(plain(Fmt.buildMatchdayFeed({ ncaam: { matches: games } }, state, "all", now).map(m => m.id)), ["mine-next", "mine-done"])
  const noon = new Date(2026, 11, 26, 12)
  assert.equal(Fmt.dayLabel(noon.toISOString(), noon), "")
  assert.equal(Fmt.dayLabel(new Date(2026, 11, 27, 1).toISOString(), noon), "Tomorrow")
  assert.equal(Fmt.dayLabel(new Date(2026, 11, 29, 1).toISOString(), noon), "Tue 29 Dec")
})

test("Team picker: followed first, searchable, bounded", () => {
  const teams = Model.teamOptionsForSport("ncaaf", [])
  const all = Fmt.pickerOptions(teams, ["251", "99999"], "", 40)
  assert.deepEqual(plain(all.items.slice(0, 2)).map(t => t.label), ["Texas Longhorns", "Team 99999"])
  assert.equal(all.items.length, 40)
  assert.ok(all.hidden > 600)
  const found = Fmt.pickerOptions(teams, [], "texas tech", 40)
  assert.deepEqual(plain(found.items).map(t => t.value), ["2641"])
  for (const list of [Model.supportedLeagues, Model.nbaTeams, Model.f1Drivers]) assert.ok(list.every(t => t.value && t.label))
})

test("Polling: followed sports stay fresh in the background", () => {
  const base = { sport: "nba", slowRefreshMs: 900000, nowMs: 1e12 }
  assert.equal(Policy.sportPollDelay(base), 900000)
  assert.equal(Policy.sportPollDelay({ ...base, followedLive: true }), 15000)
  assert.equal(Policy.sportPollDelay({ ...base, anyLive: true }), 900000)
  assert.equal(Policy.sportPollDelay({ ...base, anyLive: true, viewing: true }), 15000)
  assert.equal(Policy.sportPollDelay({ ...base, viewing: true }), 60000)
  assert.equal(Policy.sportPollDelay({ ...base, nextStartMs: 1e12 + 300000 }), 300000)
  assert.equal(Policy.sportPollDelay({ ...base, nextStartMs: 1e12 - 300000 }), 60000)
  assert.equal(Policy.sportPollDelay({ ...base, failed: true, followedLive: true }), 60000)
})

test("ESPN logos are accepted, and schools with the same abbreviation do not share one", () => {
  assert.ok(Model.isTrustedCrestUrl("https://a.espncdn.com/i/teamlogos/ncaa/500/251.png", "ncaaf"))
  assert.equal(Model.darkCrestUrl("https://a.espncdn.com/i/teamlogos/ncaa/500/251.png"), "https://a.espncdn.com/i/teamlogos/ncaa/500-dark/251.png")
  assert.equal(Model.darkCrestUrl("https://a.espncdn.com/i/teamlogos/nba/500/sa.png"), "")
  assert.notEqual(Model.crestCacheKey("ncaaf", "1", "USC"), Model.crestCacheKey("ncaaf", "2", "USC"))
})

test("live clocks are split so the badge fits the narrow match-row column", () => {
  const parts = text => { const p = Fmt.liveClockParts(text); return [p.clock, p.period] }
  assert.deepEqual(parts("9:36 - 2nd"), ["9:36", "2nd"])
  assert.deepEqual(parts("0:18 - OT"), ["0:18", "OT"])
  assert.deepEqual(parts("Q3 8:44"), ["8:44", "Q3"])
  assert.deepEqual(parts("End of 3rd"), ["End", "3rd"])
  assert.deepEqual(parts("Bot 10th"), ["Bot", "10th"])
  assert.deepEqual(parts("Halftime"), ["Half", ""])
  assert.deepEqual(parts("Rain Delay"), ["LIVE", "Rain Delay"])
  assert.deepEqual(parts("\u200e90+4\u2019\u200e"), ["90+4\u2019", ""])
  assert.deepEqual(parts(""), ["LIVE", ""])
})
