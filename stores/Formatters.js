.pragma library

// Formatting, smart time-window spoiler shield, cross-sport ticker builders,
// hero deduplication, and unified Matchday aggregation helpers.

var PRO_SPORTS = ["nfl", "nba", "mlb", "nhl", "football", "f1"]
var COLLEGE_SPORTS = ["ncaaf", "ncaam", "ncaaw", "ncaab", "ncaas", "ncaah"]
var SPORT_ORDER = PRO_SPORTS.concat(COLLEGE_SPORTS)

// College sports share clocks, cards and icons with a pro sport.
var SPORT_FAMILY = { ncaaf: "nfl", ncaam: "nba", ncaaw: "nba", ncaab: "mlb", ncaas: "mlb", ncaah: "nhl" }

var SPORT_LABELS = {
  matchday: "Matchday",
  football: "Soccer",
  f1: "F1",
  nba: "NBA",
  nfl: "NFL",
  mlb: "MLB",
  nhl: "NHL",
  ncaaf: "College Football",
  ncaam: "Men's College Basketball",
  ncaaw: "Women's College Basketball",
  ncaab: "College Baseball",
  ncaas: "College Softball",
  ncaah: "Men's College Hockey"
}

// Top bar labels. These always sit beside a PRO or COLLEGE heading.
var SPORT_SHORT_LABELS = {
  ncaaf: "Football",
  ncaam: "Men's BB",
  ncaaw: "Women's BB",
  ncaab: "Baseball",
  ncaas: "Softball",
  ncaah: "Hockey"
}

function sportShortLabel(id) {
  return SPORT_SHORT_LABELS[id] || sportLabel(id)
}

// Tiny label under a game's time, where the full name does not fit.
function sportBadgeLabel(id) {
  return isCollegeSport(id) ? String(id).toUpperCase() : sportLabel(id)
}

// "" for today, so only games on another day carry a date.
function dayLabel(time, nowMs) {
  var t = Date.parse(String(time || ""))
  if (isNaN(t)) return ""
  var d = new Date(t)
  var now = new Date(Number(nowMs) || Date.now())
  var days = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 86400000)
  if (days === 0) return ""
  if (days === 1) return "Tomorrow"
  if (days === -1) return "Yesterday"
  var weekday = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][d.getDay()]
  var month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][d.getMonth()]
  return weekday + " " + d.getDate() + " " + month
}

function sportFamily(id) {
  return SPORT_FAMILY[id] || String(id || "football")
}

function isCollegeSport(id) {
  return COLLEGE_SPORTS.indexOf(String(id || "")) !== -1
}

// Sports switched on in Settings, in display order.
function enabledSports(savedState, group) {
  var list = group || SPORT_ORDER
  var on = savedState ? savedState.enabledSports : null
  if (!Array.isArray(on) || on.length === 0) return list.slice()
  return list.filter(function(id) { return on.indexOf(id) !== -1 })
}

function sportLabel(id) {
  return SPORT_LABELS[String(id || "football")] || "Sports"
}

function isScoreHidden(match, antiSpoiler, spoilerWindowHours, revealedMatchIds, nowMs) {
  if (!match) return false
  var st = String(match.status || "")
  if (st !== "live" && st !== "finished") return false
  var id = String(match.id || "")
  if (id && revealedMatchIds && revealedMatchIds[id] === true) return false
  if (antiSpoiler === true) return true
  var winHours = Number(spoilerWindowHours || 0)
  if (winHours > 0 && match.time) {
    var startMs = Date.parse(String(match.time))
    var now = Number(nowMs) || Date.now()
    if (!isNaN(startMs) && startMs <= now && (now - startMs) <= winHours * 3600000) {
      return true
    }
  }
  return false
}

function teamCode(team) {
  if (!team) return "TBC"
  if (team.abbr && String(team.abbr).trim() !== "") return String(team.abbr).trim().toUpperCase().slice(0, 4)
  var raw = String(team.shortName || team.name || "").trim()
  if (!raw) return "TBC"
  var cleaned = raw.normalize ? raw.normalize("NFD").replace(/[\u0300-\u036f]/g, "") : raw
  cleaned = cleaned.replace(/[^A-Za-z0-9\s]/g, " ").trim()
  if (!cleaned) return raw.slice(0, 3).toUpperCase()
  var parts = cleaned.split(/\s+/)
  if (parts.length === 1) return parts[0].slice(0, 3).toUpperCase()
  if (parts.length === 2) {
    var p0 = parts[0].toUpperCase()
    var p1 = parts[1].toUpperCase()
    var prefixes = { "FC": 1, "SC": 1, "CF": 1, "SL": 1, "AC": 1, "AS": 1, "CD": 1 }
    var suffixes = { "FC": 1, "SC": 1, "CF": 1, "CP": 1 }
    if (p0.length === 2 && prefixes[p0]) return (p0 + p1.charAt(0)).slice(0, 3)
    if (p1.length === 2 && suffixes[p1]) return (p0.charAt(0) + p1).slice(0, 3)
    return (p0.charAt(0) + p1.slice(0, 2)).slice(0, 3)
  }
  return (parts[0].charAt(0) + parts[1].charAt(0) + parts[2].charAt(0)).toUpperCase()
}

function mlbBasesGlyph(sit) {
  if (!sit) return ""
  var b1 = sit.onFirst ? "●" : "○"
  var b2 = sit.onSecond ? "●" : "○"
  var b3 = sit.onThird ? "●" : "○"
  return b1 + b2 + b3
}

function formatBarTicker(match, sport, antiSpoiler, f1Live) {
  if (!match) return ""
  var s = String(sport || match.sport || "football")
  if (s === "f1") {
    if (f1Live && f1Live.runningOrder && f1Live.runningOrder.length > 0) {
      var ldr = f1Live.runningOrder[0]
      var lapStr = f1Live.lap > 0 ? (" L" + f1Live.lap) : ""
      return (ldr.code || "P1") + " P1" + lapStr
    }
    return (match.home && match.home.shortName ? match.home.shortName : "F1 GP") + " LIVE"
  }
  var hc = teamCode(match.home)
  var ac = teamCode(match.away)
  if (antiSpoiler) {
    return hc + " vs " + ac + (match.liveTime ? " · " + match.liveTime : "")
  }
  var score = String(match.homeScore) + "-" + String(match.awayScore)
  if (sportFamily(s) === "mlb" && match.situation) {
    var bases = mlbBasesGlyph(match.situation)
    return hc + " " + score + " " + (match.liveTime || "LIVE") + (bases ? " " + bases : "")
  }
  var clk = String(match.liveTime || "").replace(/[\u200e\u200f]/g, "").trim()
  return hc + " " + score + " " + ac + (clk ? " · " + clk : "")
}

function formatVerticalPill(match, sport, antiSpoiler, f1Live) {
  if (!match) return { top: "", bottom: "" }
  var s = String(sport || match.sport || "football")
  if (s === "f1") {
    var code = (f1Live && f1Live.runningOrder && f1Live.runningOrder.length > 0) ? (f1Live.runningOrder[0].code || "P1") : "F1"
    var lap = (f1Live && f1Live.lap > 0) ? ("L" + f1Live.lap) : "GP"
    return { top: code, bottom: lap }
  }
  var hc = teamCode(match.home)
  var ac = teamCode(match.away)
  if (antiSpoiler) return { top: hc, bottom: ac }
  return {
    top: hc + " " + String(match.homeScore !== undefined ? match.homeScore : ""),
    bottom: ac + " " + String(match.awayScore !== undefined ? match.awayScore : "")
  }
}

// Splits a provider clock for narrow match rows: a short badge and, beneath it,
// the period. "9:36 - 2nd" -> 9:36 / 2nd, "End of 3rd" -> End / 3rd.
function liveClockParts(liveTime) {
  var clk = String(liveTime || "").replace(/[\u200e\u200f]/g, "").trim()
  if (!clk) return { clock: "LIVE", period: "" }
  var m = clk.match(/^(\d+:\d+|\d*\.\d+)\s*-\s*(.+)$/)
  if (m) return { clock: m[1], period: m[2] }
  m = clk.match(/^(Q\d|OT)\s+(\d+:\d+)$/i)
  if (m) return { clock: m[2], period: m[1] }
  m = clk.match(/^(End|Top|Bot|Bottom|Mid|Middle)\s+(?:of\s+)?(.+)$/i)
  if (m) return { clock: m[1].slice(0, 3), period: m[2] }
  if (/^half\s?time$/i.test(clk)) return { clock: "Half", period: "" }
  if (clk.length > 6) return { clock: "LIVE", period: clk }
  return { clock: clk, period: "" }
}

function matchProgressRatio(match) {
  if (!match) return 0
  if (match.status === "finished") return 1.0
  if (match.status !== "live") return 0.0
  var s = String(match.sport || "football")
  var clk = String(match.liveTime || "").replace(/[\u200e\u200f]/g, "")
  if (s === "football") {
    if (clk === "HT") return 0.5
    var m = clk.match(/(\d+)/)
    return m ? Math.min(1.0, Math.max(0.05, parseInt(m[1], 10) / 90.0)) : 0.35
  }
  var family = sportFamily(s)
  if (family === "mlb") {
    var inn = clk.match(/(\d+)/)
    return inn ? Math.min(1.0, Math.max(0.08, parseInt(inn[1], 10) / 9.0)) : 0.5
  }
  if (family === "nba" || family === "nfl") {
    // ESPN sends "8:44 - 3rd"; sample data uses "Q3 8:44".
    var q = clk.match(/Q(\d)/i) || clk.match(/(\d)(?:st|nd|rd|th)/i)
    return q ? Math.min(1.0, Math.max(0.1, parseInt(q[1], 10) / (s === "ncaam" ? 2.0 : 4.0))) : 0.5
  }
  if (family === "nhl") {
    var p = clk.match(/(\d)(?:st|nd|rd|th)/i)
    return p ? Math.min(1.0, Math.max(0.15, parseInt(p[1], 10) / 3.0)) : 0.5
  }
  return 0.55
}

// Suppresses the Hero Stage match from the list immediately below (zero duplicates!).
function dedupeMatches(matches, heroMatchId) {
  if (!Array.isArray(matches)) return []
  var hid = String(heroMatchId || "")
  if (!hid) return matches
  var out = []
  for (var i = 0; i < matches.length; i++) {
    if (matches[i] && String(matches[i].id || "") !== hid) out.push(matches[i])
  }
  return out
}

function isFollowedInState(match, savedState) {
  if (!match || !savedState) return false
  var s = String(match.sport || "football")
  var cfg = savedState[s]
  if (!cfg || !Array.isArray(cfg.teamIds) || cfg.teamIds.length === 0) return false
  if (s === "f1") return true
  var hId = String(match.home && match.home.id || "")
  var aId = String(match.away && match.away.id || "")
  for (var i = 0; i < cfg.teamIds.length; i++) {
    var tid = String(cfg.teamIds[i])
    if (tid && (tid === hId || tid === aId)) return true
  }
  return false
}

function followedSportsList(savedState) {
  var list = []
  if (!savedState) return list
  var order = enabledSports(savedState)
  for (var i = 0; i < order.length; i++) {
    var s = order[i]
    var cfg = savedState[s]
    if (cfg && Array.isArray(cfg.teamIds) && cfg.teamIds.length > 0) list.push(s)
  }
  return list
}

// Soccer teams arrive with their whole season, so Matchday shows a window.
var MATCHDAY_PAST_MS = 3 * 86400000
var MATCHDAY_AHEAD_MS = 14 * 86400000

function buildMatchdayFeed(sportSnapshots, savedState, filterMode, nowMs) {
  var now = Number(nowMs) || Date.now()
  var mode = String(filterMode || "all")
  var items = []
  var seen = {}

  var order = enabledSports(savedState)
  for (var i = 0; i < order.length; i++) {
    var s = order[i]
    var snap = sportSnapshots && sportSnapshots[s]
    var matches = (snap && Array.isArray(snap.matches)) ? snap.matches : []
    for (var j = 0; j < matches.length; j++) {
      var m = matches[j]
      if (!m || !m.id || seen[m.id]) continue
      if (!isFollowedInState(m, savedState)) continue
      seen[m.id] = true

      var st = String(m.status || "upcoming")
      var tMs = Date.parse(String(m.time || ""))
      if (!isNaN(tMs) && st !== "live" && (tMs < now - MATCHDAY_PAST_MS || tMs > now + MATCHDAY_AHEAD_MS)) continue
      var isToday = !isNaN(tMs) && Math.abs(tMs - now) <= 18 * 3600000

      if (mode === "live" && st !== "live") continue
      if (mode === "today" && !(st === "live" || isToday)) continue
      if (mode === "upcoming" && st !== "upcoming") continue
      if (mode === "results" && st !== "finished") continue

      items.push(m)
    }
  }

  var rank = { live: 0, upcoming: 1, finished: 2, cancelled: 3 }
  items.sort(function(a, b) {
    var ra = rank[a.status] !== undefined ? rank[a.status] : 9
    var rb = rank[b.status] !== undefined ? rank[b.status] : 9
    if (ra !== rb) return ra - rb
    var ta = Date.parse(String(a.time || "")) || 0
    var tb = Date.parse(String(b.time || "")) || 0
    return ra === 2 ? (tb - ta) : (ta - tb)
  })
  return items
}

// Schedule order: live, then upcoming, then results, with followed teams first
// in each. A busy college day has 80+ games, so plain time order buries them.
function orderSchedule(matches, savedState) {
  var source = Array.isArray(matches) ? matches : []
  var rank = { live: 0, upcoming: 1, finished: 2, cancelled: 3 }
  var rows = source.filter(function(m) { return !!m }).map(function(m, i) {
    var t = Date.parse(String(m.time || ""))
    return {
      match: m, index: i, time: isNaN(t) ? Infinity : t,
      rank: rank[m.status] !== undefined ? rank[m.status] : 9,
      followed: isFollowedInState(m, savedState) ? 0 : 1
    }
  })
  rows.sort(function(a, b) {
    if (a.rank !== b.rank) return a.rank - b.rank
    if (a.followed !== b.followed) return a.followed - b.followed
    if (a.time !== b.time) return a.rank === 2 ? b.time - a.time : a.time - b.time
    return a.index - b.index
  })
  return rows.map(function(r) { return r.match })
}

// "Southeastern Conference" -> "Southeastern",
// "Sun Belt Conference · Sun Belt - East" -> "Sun Belt - East"
function shortGroupName(name) {
  var full = String(name || "")
  if (full === "American Football Conference") return "AFC"
  if (full === "National Football Conference") return "NFC"
  // "Sun Belt Conference · East" becomes "Sun Belt East"
  return full.replace(/ Conference(?= \u00b7 |$)/, "").replace(" \u00b7 ", " ")
}

// Settings picker: followed teams first, then name matches, capped for layout.
function pickerOptions(options, followedIds, query, limit) {
  var source = Array.isArray(options) ? options : []
  var ids = Array.isArray(followedIds) ? followedIds.map(String) : []
  var words = String(query || "").trim().toLowerCase().split(/\s+/).filter(function(w) { return w !== "" })
  var followed = [], others = [], known = {}
  for (var i = 0; i < source.length; i++) {
    var o = source[i]
    var on = ids.indexOf(String(o.value)) !== -1
    if (on) known[String(o.value)] = true
    var text = (String(o.label) + " " + String(o.description || "")).toLowerCase()
    if (!words.every(function(w) { return text.indexOf(w) !== -1 })) continue
    ;(on ? followed : others).push(o)
  }
  if (words.length === 0) {
    for (var k = 0; k < ids.length; k++) {
      if (!known[ids[k]]) followed.push({ value: ids[k], label: "Team " + ids[k], description: "" })
    }
  }
  var max = Number(limit) || 40
  var shown = followed.concat(others.slice(0, Math.max(0, max - followed.length)))
  return { items: shown, hidden: followed.length + others.length - shown.length }
}

function relativeAgeText(dateVal) {
  if (!dateVal) return "Just now"
  var ts = dateVal instanceof Date ? dateVal.getTime() : Number(dateVal)
  if (!isFinite(ts) || ts <= 0) return "Syncing"
  var sec = Math.max(0, Math.floor((Date.now() - ts) / 1000))
  if (sec < 5) return "now"
  if (sec < 60) return sec + "s"
  var min = Math.floor(sec / 60)
  if (min < 60) return min + "m"
  return Math.floor(min / 60) + "h"
}

function fuzzyMatch(query, haystack) {
  var q = String(query || "").trim().toLowerCase()
  if (!q) return true
  var h = String(haystack || "").toLowerCase()
  if (h.indexOf(q) !== -1) return true
  var qi = 0
  for (var i = 0; i < h.length && qi < q.length; i++) {
    if (h.charAt(i) === q.charAt(qi)) qi++
  }
  return qi === q.length
}
