import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import "SportsModel.js" as Model
import "controllers/PanelPolicy.js" as Policy
import "controllers/PanelDiagnostics.js" as Diagnostics
import "controllers/PanelState.js" as PanelState
import "stores/ServiceStore.js" as Store
import "stores/Formatters.js" as Fmt

// True Singleton Service for OmaSports v2.0 ("The Broadcast Command Center").
// Owns:
//   - Single persistent NDJSON worker (`worker/omasports_worker.py`, 100% stdlib)
//   - SQLite WAL instant SWR snapshots & indexed crest cache (<2 ms)
//   - Unified cross-sport Matchday scheduler & notification diffing
//   - IpcHandler for Omarchy shell shortcuts, visual tests, HUD, and Command Palette
//   - Lazy Loaders for MatchdayHud.qml and CommandPalette.qml (zero idle cost!)
Item {
  id: root

  property string omarchyPath: ""
  property var shell: null
  property var manifest: null
  property var pluginRegistry: null

  readonly property string pluginVersion: "2.0.0"

  // ---- Core Reactive State ------------------------------------------------
  property bool matchdayMode: false
  property string matchdayFilter: "all"       // "all" | "live" | "today" | "upcoming" | "results"
  property string activeSport: "football"
  property int tabIndex: 0                    // 0=Schedule, 1=Live, 2=Standings, 3=News
  property bool showingSettings: false
  property string scheduleSubSection: "all"   // "all" | "upcoming" | "recent" | "news"
  property string standingsGroup: ""
  property string standingsLeagueId: "47"

  // Preferences & saved state
  property var savedState: Model.defaultState()
  property bool stateLoaded: false
  property var selectedLeagueIds: ["47"]
  property var selectedTeamIds: []
  property bool antiSpoiler: false
  property int spoilerWindowHours: 0
  property bool enableNotifications: true
  property bool backgroundUpdates: true
  property bool showBarTicker: true
  property bool showSpotlight: true
  property bool showNewsWire: true
  property bool reduceMotion: false
  property bool openf1TokenEnabled: false
  property string openf1Token: ""
  property var broadcastUrls: ({})
  property var revealedMatchIds: ({})

  // Surface visibility & testing hooks
  property bool hudVisible: false
  property string hudPosition: "top-right"
  property int hudCarouselIndex: 0
  property string hudDismissedMatchId: ""
  property bool autoShowHudOnLive: false
  property bool paletteVisible: false
  property bool spotlightExpanded: false
  property bool recentExpanded: false
  property string activePitchSubTab: "overview"
  property string activeF1SubTab: "tower"
  property bool suppressFocus: false
  property string targetScreenName: ""
  property bool mockModeOverride: false
  readonly property bool mockMode: mockModeOverride || Quickshell.env("OMASPORTS_MOCK") === "1"

  // Cross-sport snapshots & active sport data
  property var sportSnapshots: ({})
  property var allMatches: []
  property var standingsMap: ({})
  property var matchDetails: ({})
  property var matchEvents: ({})
  property var matchStats: ({})
  property var matchMomentum: ({})
  property var matchShotmap: ({})
  property var matchLineup: ({})
  property var matchForm: ({})
  property var matchBroadcasts: ({})
  property var matchLeaders: ({})
  property var f1Live: ({})
  property var f1Stints: []
  property var f1Podium: []
  property var f1Pole: null
  property var leagueNews: []
  property var knownLogoKeys: ({})

  // Status, polling & diagnostics
  property bool loading: false
  property string errorMessage: ""
  property var failedLeagues: []
  property date lastUpdated: new Date(0)
  property bool loadedFromCache: false
  property int requestSerial: 0
  property int monitoringEpoch: 0             // bumped on pause; older replies are dropped
  property var inflightSports: ({})
  property var sportFetchedAt: ({})           // sport -> ms of its last attempt
  property var sportFailed: ({})
  property var failedLogoKeys: ({})
  property bool notificationBaselinePending: true
  property var lastSeenMatches: ({})
  property double lastIpcMutationMs: 0
  property string lastExportedIcsPath: ""
  property string statusBannerText: ""
  property int tickerRotateIndex: 0
  property string scoreFlashMatchId: ""
  property string scoreFlashLabel: ""

  // Worker IPC bookkeeping
  property bool workerReady: false
  property int nextReqId: 1
  property var pendingCallbacks: ({})
  property var queuedRequests: []

  // ---- Computed Projections -----------------------------------------------
  property var activePanel: null
  readonly property bool panelOpened: !!(activePanel && activePanel.opened === true)
  // Not from the panel's own handler: this binding updates after it, so closing
  // the panel would still look open and polling would carry on.
  onPanelOpenedChanged: reconcileMonitoring()
  readonly property var followedSports: Fmt.followedSportsList(savedState)
  readonly property bool hasFollowedTeams: followedSports.length > 0
  readonly property var enabledSports: Fmt.enabledSports(savedState)

  readonly property var matchdayMatches: Fmt.buildMatchdayFeed(sportSnapshots, savedState, matchdayFilter, Date.now())

  readonly property var liveMatchesAllSports: {
    var out = []
    var seen = {}
    for (var i = 0; i < enabledSports.length; i++) {
      var s = enabledSports[i]
      var snap = sportSnapshots[s]
      var list = (snap && Array.isArray(snap.matches)) ? snap.matches : []
      for (var j = 0; j < list.length; j++) {
        var m = list[j]
        if (m && m.status === "live" && m.id && !seen[m.id]) {
          seen[m.id] = true
          out.push(m)
        }
      }
    }
    return out
  }

  readonly property var followedLiveMatches: {
    var out = []
    var all = liveMatchesAllSports
    for (var i = 0; i < all.length; i++) {
      if (Fmt.isFollowedInState(all[i], savedState)) out.push(all[i])
    }
    return out
  }

  readonly property var activeSportLiveMatches: {
    var live = Model.liveMatches(allMatches)
    return activeSport === "f1" ? live : Fmt.orderSchedule(live, savedState)
  }
  readonly property int liveCount: matchdayMode ? followedLiveMatches.length : activeSportLiveMatches.length

  readonly property var featuredMatch: {
    if (matchdayMode) {
      if (followedLiveMatches.length > 0) return followedLiveMatches[0]
      return matchdayMatches.length > 0 ? matchdayMatches[0] : null
    }
    var followed = Model.matchesForTeam(allMatches, selectedTeamIds, activeSport)
    return Model.featuredMatchForTeam(followed) || Model.featuredMatchForTeam(allMatches)
  }

  readonly property var barTickerMatch: {
    if (followedLiveMatches.length > 0) {
      return followedLiveMatches[tickerRotateIndex % followedLiveMatches.length]
    }
    if (featuredMatch && featuredMatch.status === "live") return featuredMatch
    return null
  }

  readonly property bool favoriteLive: followedLiveMatches.length > 0 || !!(featuredMatch && featuredMatch.status === "live")
  readonly property string favoriteLiveState: {
    var m = barTickerMatch
    if (!m) return ""
    var cfg = savedState[m.sport]
    var tids = (cfg && cfg.teamIds) ? cfg.teamIds : selectedTeamIds
    return Model.matchLiveStateForTeams(m, tids) || ""
  }
  readonly property string favoriteSummary: {
    var m = barTickerMatch
    if (!m) return ""
    var hidden = isMatchScoreHidden(m)
    return Fmt.formatBarTicker(m, m.sport, hidden, m.sport === "f1" ? f1Live : null)
  }
  readonly property var verticalPill: {
    var m = barTickerMatch
    if (!m) return { top: "", bottom: "" }
    return Fmt.formatVerticalPill(m, m.sport, isMatchScoreHidden(m), m.sport === "f1" ? f1Live : null)
  }
  readonly property string barSportKey: {
    if (barTickerMatch && barTickerMatch.sport) return String(barTickerMatch.sport)
    return matchdayMode ? "matchday" : activeSport
  }

  readonly property var hudMatches: {
    if (followedLiveMatches.length > 0) return followedLiveMatches
    if (activeSportLiveMatches.length > 0) return activeSportLiveMatches
    return featuredMatch ? [featuredMatch] : []
  }

  readonly property var hudActiveMatch: {
    if (hudMatches.length === 0) return null
    var idx = Math.max(0, hudCarouselIndex % hudMatches.length)
    return hudMatches[idx]
  }

  function liveCountForSport(sportId) {
    var snap = sportSnapshots[sportId]
    if (!snap || !Array.isArray(snap.matches)) return 0
    var n = 0
    for (var i = 0; i < snap.matches.length; i++) {
      if (snap.matches[i] && snap.matches[i].status === "live") n++
    }
    return n
  }

  function isMatchScoreHidden(match) {
    return Fmt.isScoreHidden(match, antiSpoiler, spoilerWindowHours, revealedMatchIds, Date.now())
  }

  function toggleRevealScore(matchId) {
    var id = String(matchId || "")
    if (!id) return
    var next = Object.assign({}, revealedMatchIds)
    if (next[id]) delete next[id]
    else next[id] = true
    revealedMatchIds = next
  }

  // ---- Persistent NDJSON Worker (`worker/omasports_worker.py`) -----------
  readonly property string workerScriptPath: {
    var value = String(Qt.resolvedUrl("worker/omasports_worker.py") || "")
    if (value.indexOf("file://") === 0) value = value.slice(7)
    try { return decodeURIComponent(value) } catch (e) { return value }
  }

  Process {
    id: workerProc
    command: ["/usr/bin/python3", "-I", "-S", root.workerScriptPath]
    stdinEnabled: true
    clearEnvironment: true
    environment: ({
      "HOME": String(Quickshell.env("HOME") || ""),
      "LANG": "C.UTF-8",
      "LC_ALL": "C.UTF-8",
      "XDG_RUNTIME_DIR": String(Quickshell.env("XDG_RUNTIME_DIR") || ""),
      "DBUS_SESSION_BUS_ADDRESS": String(Quickshell.env("DBUS_SESSION_BUS_ADDRESS") || ""),
      "DISPLAY": String(Quickshell.env("DISPLAY") || ""),
      "WAYLAND_DISPLAY": String(Quickshell.env("WAYLAND_DISPLAY") || "")
    })

    stdout: SplitParser {
      onRead: function(line) {
        var text = String(line || "").trim()
        if (!text || text.length > 8 * 1024 * 1024) return
        try {
          var msg = JSON.parse(text)
          root.handleWorkerMessage(msg)
        } catch (e) {}
      }
    }

    onExited: function() {
      root.workerReady = false
      root.failLostRequests()
      if (!root.shuttingDown) {
        workerRestartTimer.restart()
      }
    }
  }

  property bool shuttingDown: false

  Timer {
    id: workerRestartTimer
    interval: 1500
    repeat: false
    onTriggered: {
      if (!root.shuttingDown && !workerProc.running) {
        workerProc.running = true
      }
    }
  }

  function sendWorkerRequest(op, params, callback) {
    var id = nextReqId++
    var req = Object.assign({ id: id, op: op }, params || {})
    if (typeof callback === "function") {
      pendingCallbacks[id] = callback
    }
    var line = JSON.stringify(req) + "\n"
    if (workerProc.running && workerReady) {
      workerProc.write(line)
    } else {
      queuedRequests.push({ id: id, line: line })
      if (!workerProc.running && !shuttingDown) workerProc.running = true
    }
    return id
  }

  function handleWorkerMessage(msg) {
    if (!msg || typeof msg !== "object") return
    if (msg.event === "ready") {
      workerReady = true
      var q = queuedRequests.slice()
      queuedRequests = []
      for (var i = 0; i < q.length; i++) {
        if (workerProc.running) workerProc.write(q[i].line)
      }
      return
    }
    var id = msg.id
    if (id !== undefined && id !== null && pendingCallbacks[id]) {
      var cb = pendingCallbacks[id]
      delete pendingCallbacks[id]
      try { cb(msg) } catch (e) { console.warn("OmaSports: reply handling failed: " + e) }
    }
  }

  // Requests sent to a worker that then died never get a reply. Answer them
  // here, or their sports would stay "loading" and never be polled again.
  function failLostRequests() {
    var waiting = {}
    for (var i = 0; i < queuedRequests.length; i++) waiting[queuedRequests[i].id] = true
    for (var id in pendingCallbacks) {
      if (!waiting[id]) handleWorkerMessage({ id: id, ok: false, error: "WorkerExited" })
    }
  }

  // ---- State Persistence & Crest Cache ------------------------------------
  function loadState() {
    sendWorkerRequest("state-read", {}, function(resp) {
      if (!resp || !resp.ok || !resp.data) {
        // Never fall back to defaults here: the next save would replace the
        // user's favorites with them.
        if (!shuttingDown) stateRetryTimer.restart()
        return
      }
      applySavedState(resp.data.data ? Model.parseState(resp.data.data) : Model.defaultState())
      stateLoaded = true
      scanLogoCache()
      if (mockMode) {
        finishMockRound()
      } else {
        hydrateActiveSnapshotThenRefresh()
      }
    })
  }

  Timer {
    id: stateRetryTimer
    interval: 3000
    repeat: false
    onTriggered: root.loadState()
  }

  function applySavedState(st) {
    savedState = st || Model.defaultState()
    activeSport = String(savedState.sport || "football")
    if (savedState.antiSpoiler !== undefined) antiSpoiler = savedState.antiSpoiler === true
    if (savedState.spoilerWindowHours !== undefined) spoilerWindowHours = Number(savedState.spoilerWindowHours || 0)
    if (savedState.notifications !== undefined) enableNotifications = savedState.notifications === true
    if (savedState.backgroundUpdates !== undefined) backgroundUpdates = savedState.backgroundUpdates === true
    if (savedState.showBarTicker !== undefined) showBarTicker = savedState.showBarTicker === true
    if (savedState.showSpotlight !== undefined) showSpotlight = savedState.showSpotlight === true
    if (savedState.showNewsWire !== undefined) showNewsWire = savedState.showNewsWire === true
    if (savedState.reduceMotion !== undefined) reduceMotion = savedState.reduceMotion === true
    if (savedState.openf1TokenEnabled !== undefined) openf1TokenEnabled = savedState.openf1TokenEnabled === true
    if (savedState.openf1Token !== undefined) openf1Token = String(savedState.openf1Token || "")
    if (savedState.broadcastUrls && typeof savedState.broadcastUrls === "object") broadcastUrls = savedState.broadcastUrls
    syncSportSelectionFromState(activeSport)
  }

  function syncSportSelectionFromState(sport) {
    var cfg = savedState && savedState[sport] ? savedState[sport] : {}
    selectedTeamIds = Model.normalizeTeamIds(cfg.teamIds || [], sport)
    if (sport === "football") {
      selectedLeagueIds = Model.normalizeLeagueIds(cfg.leagueIds || ["47"])
      standingsLeagueId = String(cfg.standingsLeagueId || selectedLeagueIds[0] || "47")
    }
    standingsGroup = String(cfg.standingsGroup || "")
    standingsGroupChosen = false
  }
  // Only a table the user clicked is saved, never one picked for them.
  property bool standingsGroupChosen: false

  function persistState() {
    if (!stateLoaded) return
    var next = Object.assign({}, savedState)
    next.sport = activeSport
    next.antiSpoiler = antiSpoiler
    next.spoilerWindowHours = spoilerWindowHours
    next.notifications = enableNotifications
    next.backgroundUpdates = backgroundUpdates
    next.showBarTicker = showBarTicker
    next.showSpotlight = showSpotlight
    next.showNewsWire = showNewsWire
    next.reduceMotion = reduceMotion
    next.openf1TokenEnabled = openf1TokenEnabled
    next.openf1Token = openf1Token
    next.broadcastUrls = broadcastUrls
    var sCfg = Object.assign({}, next[activeSport] || {})
    sCfg.teamIds = selectedTeamIds
    if (activeSport === "football") {
      sCfg.leagueIds = selectedLeagueIds
      sCfg.standingsLeagueId = standingsLeagueId
    }
    if (standingsGroupChosen) sCfg.standingsGroup = standingsGroup
    next[activeSport] = sCfg
    savedState = next
    sendWorkerRequest("state-write", { payload: JSON.stringify(next) })
  }

  function scanLogoCache() {
    sendWorkerRequest("cache-scan", {}, function(resp) {
      if (!resp || !resp.ok || !resp.data || !Array.isArray(resp.data.keys)) return
      var map = {}
      for (var i = 0; i < resp.data.keys.length; i++) map[resp.data.keys[i]] = true
      knownLogoKeys = map
    })
  }

  function downloadMissingLogos() {
    if (mockMode) return
    var items = []
    var seen = {}
    function queueTeam(sport, team) {
      if (!team || !team.logo) return
      var key = Model.crestCacheKey(sport, team.id, team.abbr)
      if (!key || seen[key] || !Model.isTrustedCrestUrl(team.logo, sport)) return
      seen[key] = true
      var url = String(team.logo)
      // Navy or black college logos vanish on a dark theme; ESPN has a second set.
      var darkUrl = darkTheme ? Model.darkCrestUrl(url) : ""
      if (darkUrl && !failedLogoKeys[key + "-dark"]) { key += "-dark"; url = darkUrl }
      if (!knownLogoKeys[key] && !failedLogoKeys[key]) items.push({ key: key, url: url })
    }
    var mList = followedMatchesOf(followedSports).concat(matchdayMode ? [] : allMatches)
    for (var i = 0; i < mList.length; i++) {
      var m = mList[i]
      if (!m || m.sport === "f1") continue
      queueTeam(m.sport || activeSport, m.home)
      queueTeam(m.sport || activeSport, m.away)
    }
    // Only the table on screen: college basketball has over 360 teams.
    var rows = (!matchdayMode && activeSport !== "f1" && standingsMap[standingsGroup]) || []
    for (var r = 0; r < rows.length; r++) queueTeam(activeSport, rows[r])
    if (items.length === 0 || logoBatchRunning) return
    logoBatchRunning = true
    sendWorkerRequest("crest-batch", { items: items.slice(0, 48) }, function(resp) {
      logoBatchRunning = false
      if (!resp || !resp.ok || !resp.data) return
      var known = Object.assign({}, knownLogoKeys)
      var failed = Object.assign({}, failedLogoKeys)
      var ok = resp.data.ok || []
      var bad = resp.data.failed || []
      for (var k = 0; k < ok.length; k++) known[ok[k]] = true
      for (var b = 0; b < bad.length; b++) failed[bad[b]] = true
      knownLogoKeys = known
      failedLogoKeys = failed
      // More to fetch, or a dark logo is missing and the normal one is next.
      var missingDark = bad.some(function(key) { return /-dark$/.test(key) })
      if (missingDark || (ok.length > 0 && items.length > 48)) downloadMissingLogos()
    })
  }
  property bool logoBatchRunning: false
  readonly property bool darkTheme: Commons.Color.background.hslLightness < 0.5
  onDarkThemeChanged: downloadMissingLogos()

  function followedMatchesOf(sports) {
    var out = []
    for (var i = 0; i < sports.length; i++) {
      var snap = sportSnapshots[sports[i]]
      var list = snap && Array.isArray(snap.matches) ? snap.matches : []
      for (var j = 0; j < list.length; j++) {
        if (Fmt.isFollowedInState(list[j], savedState)) out.push(list[j])
      }
    }
    return out
  }

  // ---- Instant SWR Snapshot Hydration & Live Data Fetching ----------------
  // Show the last saved scores at once, then fetch whatever is due. A followed
  // sport is fetched even if its own saved scores are missing.
  function hydrateActiveSnapshotThenRefresh() {
    if (mockMode) {
      finishMockRound()
      return
    }
    var wanted = [activeSport].concat(followedSports)
    for (var i = 0; i < wanted.length; i++) {
      if (wanted.indexOf(wanted[i]) === i && !sportSnapshots[wanted[i]]) hydrateSport(wanted[i])
    }
    if (monitoringAllowed()) startRound()
  }

  function hydrateSport(sport) {
    sendWorkerRequest("snapshot-get", { sport: sport }, function(resp) {
      // A quick download can land first; never replace it with older scores.
      if (resp && resp.ok && resp.data && resp.data.snapshot && !sportSnapshots[sport]) {
        applySportSnapshot(sport, resp.data.snapshot, true)
      }
    })
  }

  function applySportSnapshot(sport, snap, fromCache) {
    if (!snap || typeof snap !== "object") return
    var nextSnaps = Object.assign({}, sportSnapshots)
    nextSnaps[sport] = snap
    sportSnapshots = nextSnaps

    if (!fromCache && isVisibleSport(sport)) lastUpdated = new Date()

    if (sport === activeSport) {
      allMatches = Array.isArray(snap.matches) ? snap.matches : []
      if (snap.standings && typeof snap.standings === "object") standingsMap = snap.standings
      if (snap.broadcasts && typeof snap.broadcasts === "object") matchBroadcasts = Object.assign({}, matchBroadcasts, snap.broadcasts)
      if (snap.leaders && typeof snap.leaders === "object") matchLeaders = Object.assign({}, matchLeaders, snap.leaders)
      leagueNews = Array.isArray(snap.news) ? snap.news : []
      if (sport === "f1") {
        if (snap.f1Live && typeof snap.f1Live === "object") f1Live = snap.f1Live
        if (Array.isArray(snap.f1Stints)) f1Stints = snap.f1Stints
      }
      failedLeagues = Array.isArray(snap.failedLeagues) ? snap.failedLeagues : []
      loadedFromCache = Boolean(fromCache)
      if (!fromCache) errorMessage = ""
      ensureStandingsSelection()
      if (!fromCache) {
        if (sport === "football" && featuredMatch && featuredMatch.pageUrl) {
          fetchMatchDetail(featuredMatch.id, featuredMatch.pageUrl, false)
        }
      }
    }
    if (!fromCache) downloadMissingLogos()
  }

  function ensureStandingsSelection() {
    var keys = Object.keys(standingsMap || {})
    if (keys.length === 0 || standingsMap[standingsGroup]) return
    // Start on a followed team's conference.
    for (var i = 0; i < keys.length; i++) {
      var rows = standingsMap[keys[i]] || []
      for (var j = 0; j < rows.length; j++) {
        if (selectedTeamIds.indexOf(String(rows[j].id)) !== -1) {
          standingsGroup = keys[i]
          return
        }
      }
    }
    standingsGroup = keys[0]
  }

  function selectStandingsGroup(name) {
    if (!standingsMap[name] || standingsGroup === name) return
    standingsGroup = name
    standingsGroupChosen = true
    persistState()
    downloadMissingLogos()
  }

  function monitoringAllowed() {
    return panelOpened || backgroundUpdates || hudVisible
  }

  function reconcileMonitoring() {
    if (!monitoringAllowed()) {
      requestSerial++
      monitoringEpoch++
      refreshTimer.stop()
      inflightSports = ({})
      sportFetchedAt = ({})
      loading = false
      // Scores missed while paused are old news, not alerts.
      lastSeenMatches = ({})
      notificationBaselinePending = true
      return
    }
    if (stateLoaded) startRound()
  }

  function isVisibleSport(sport) {
    return matchdayMode ? followedSports.indexOf(sport) !== -1 || followedSports.length === 0 && sport === activeSport : sport === activeSport
  }

  // Everything worth fetching: the sport on screen plus every followed sport,
  // so alerts and the bar ticker cover all of them.
  function trackedSports() {
    var list = followedSports.slice()
    if (list.indexOf(activeSport) === -1 && (list.length === 0 || (panelOpened && !matchdayMode))) list.push(activeSport)
    return list
  }

  function sportDueAt(sport, nowMs) {
    var last = Number(sportFetchedAt[sport] || 0)
    if (!last) return 0
    var followed = followedMatchesOf([sport])
    return last + Policy.sportPollDelay({
      sport: sport,
      failed: sportFailed[sport] === true,
      viewing: (panelOpened || hudVisible) && isVisibleSport(sport),
      followedLive: Policy.hasLiveFollowedMatch(followed),
      anyLive: liveCountForSport(sport) > 0,
      nextStartMs: Policy.nextFollowedStart(followed, nowMs),
      slowRefreshMs: Model.clampRefreshMinutes(savedState.refreshMinutes) * 60000,
      nowMs: nowMs
    })
  }

  function startRound(force) {
    if (!stateLoaded || (!monitoringAllowed() && !mockMode)) return
    requestSerial++
    if (mockMode) {
      finishMockRound()
      return
    }
    var now = Date.now()
    var list = trackedSports()
    if (force && list.indexOf(activeSport) === -1) list.push(activeSport)
    for (var i = 0; i < list.length; i++) {
      var sport = list[i]
      if ((force === true && isVisibleSport(sport)) || sportDueAt(sport, now) <= now + 500) fetchSport(sport, force === true)
    }
    scheduleNextPoll()
  }

  function updateLoading() {
    var busy = false
    for (var s in inflightSports) if (isVisibleSport(s)) busy = true
    loading = busy
  }

  function fetchSport(sport, force) {
    if (inflightSports[sport]) return
    var epoch = monitoringEpoch
    var cfg = savedState[sport] || {}
    inflightSports[sport] = true
    updateLoading()
    sendWorkerRequest("fetch-sport", {
      sport: sport,
      leagueIds: cfg.leagueIds || ["47"],
      teamIds: cfg.teamIds || [],
      includeNews: showNewsWire && sport === activeSport,
      force: force === true,
      openf1TokenEnabled: openf1TokenEnabled,
      openf1Token: openf1Token
    }, function(resp) {
      if (epoch !== root.monitoringEpoch) return
      delete inflightSports[sport]
      var ok = !!(resp && resp.ok && resp.data)
      sportFetchedAt[sport] = Date.now()
      sportFailed[sport] = !ok
      if (ok) {
        applySportSnapshot(sport, resp.data, false)
        checkNotifications(sport)
      } else if (isVisibleSport(sport)) {
        errorMessage = Fmt.sportLabel(sport) + " scores unavailable"
      }
      updateLoading()
      scheduleNextPoll()
    })
  }

  function fetchMatchDetail(matchId, pageUrl, force) {
    if (!matchId || !pageUrl || mockMode) return
    sendWorkerRequest("fetch-detail", { matchId: String(matchId), pageUrl: String(pageUrl), force: Boolean(force) }, function(resp) {
      if (!resp || !resp.ok || !resp.data || !resp.data.bundle) return
      var b = resp.data.bundle
      var id = String(resp.data.matchId || matchId)
      if (b.details) {
        var nd = Object.assign({}, matchDetails); nd[id] = b.details; matchDetails = nd
      }
      if (b.events) {
        var ne = Object.assign({}, matchEvents); ne[id] = b.events; matchEvents = ne
      }
      if (b.stats) {
        var ns = Object.assign({}, matchStats); ns[id] = b.stats; matchStats = ns
      }
      if (Array.isArray(b.momentum)) {
        var nm = Object.assign({}, matchMomentum); nm[id] = b.momentum; matchMomentum = nm
      }
      if (Array.isArray(b.shotmap)) {
        var nsm = Object.assign({}, matchShotmap); nsm[id] = b.shotmap; matchShotmap = nsm
      }
      if (b.lineup) {
        var nl = Object.assign({}, matchLineup); nl[id] = b.lineup; matchLineup = nl
      }
      if (b.form) {
        var nf = Object.assign({}, matchForm); nf[id] = b.form; matchForm = nf
      }
    })
  }

  // ---- Rich, Consistent Deterministic Mock Mode (OMASPORTS_MOCK=1) --------
  function finishMockRound() {
    var now = Date.now()
    var snaps = {}
    var bcasts = {}
    var lds = {}
    var evs = {}
    var sts = {}
    var moms = {}
    var smaps = {}
    var lins = {}
    var dets = {}
    var fms = {}

    for (var si = 0; si < Fmt.SPORT_ORDER.length; si++) {
      var sp = Fmt.SPORT_ORDER[si]
      var mock = Model.mockRound(sp, now)
      var ms = mock.matches || []

      for (var mi = 0; mi < ms.length; mi++) {
        var m = ms[mi]
        if (!m) continue
        var mid = String(m.id)
        bcasts[mid] = sp === "football" ? (mi === 0 ? "Sky Sports" : "Sport TV 1") : (sp === "f1" ? "F1 TV Pro" : "ESPN")
        m.broadcast = bcasts[mid]

        if (sp === "football" && m.status !== "upcoming") {
          // 100% timeline-consistent goals! At 25' Arsenal leads 1-0 (18' Saka ONLY — never a 68' goal at 25'!)
          var goals = []
          if (m.homeScore >= 1) goals.push({ minute: "18'", minuteNum: 18, player: "B. Saka", assist: "M. Ødegaard", isHome: true })
          if (m.awayScore >= 1) goals.push({ minute: "32'", minuteNum: 32, player: "E. Eze", assist: "J. Mateta", isHome: false })
          if (m.homeScore >= 2) goals.push({ minute: "61'", minuteNum: 61, player: "K. Havertz", assist: "D. Rice", isHome: true })
          evs[mid] = { goals: goals, redCards: [] }
          dets[mid] = {
            stadium: mid === "mock-fb-1" ? "Emirates Stadium" : "Estádio da Luz",
            city: mid === "mock-fb-1" ? "London" : "Lisbon",
            referee: "M. Oliver",
            attendance: 60240,
            hasPendingVAR: false
          }
          fms[mid] = { home: ["W", "W", "D", "W", "W"], away: ["W", "L", "W", "D", "L"] }
          sts[mid] = {
            possession: [62, 38],
            xG: ["1.48", "0.42"],
            shotsOnTarget: [5, 2],
            all: { possession: [62, 38], xG: ["1.48", "0.42"], shotsOnTarget: [5, 2] },
            firstHalf: { possession: [62, 38], xG: ["1.48", "0.42"], shotsOnTarget: [5, 2] },
            secondHalf: { possession: [55, 45], xG: ["0.65", "0.31"], shotsOnTarget: [3, 1] }
          }
          var mPts = []
          var momVals = [18, 32, 45, 22, -15, -28, 12, 54, 72, 65, 38, 20, -10, 42, 68, 84, 55, 30, 15, -22, -18, 28, 44, 62, 51]
          for (var mp = 0; mp < momVals.length; mp++) mPts.push({ minute: mp + 1, value: momVals[mp] })
          moms[mid] = mPts
          smaps[mid] = [
            // Home (ARS): 7 shots, 5 on target, 1 goal, total xG = 1.48
            { x: 95, y: 31, xG: 0.44, isGoal: true,  onTarget: true,  eventType: "Goal",         isHome: true,  minute: 18, player: "B. Saka" },
            { x: 96, y: 38, xG: 0.31, isGoal: false, onTarget: true,  eventType: "AttemptSaved", isHome: true,  minute: 24, player: "G. Martinelli" },
            { x: 91, y: 27, xG: 0.24, isGoal: false, onTarget: true,  eventType: "AttemptSaved", isHome: true,  minute: 11, player: "K. Havertz" },
            { x: 89, y: 42, xG: 0.19, isGoal: false, onTarget: true,  eventType: "AttemptSaved", isHome: true,  minute: 15, player: "L. Trossard" },
            { x: 84, y: 34, xG: 0.14, isGoal: false, onTarget: true,  eventType: "AttemptSaved", isHome: true,  minute: 22, player: "M. Ødegaard" },
            { x: 81, y: 22, xG: 0.09, isGoal: false, onTarget: false, eventType: "Miss",         isHome: true,  minute: 7,  player: "D. Rice" },
            { x: 86, y: 49, xG: 0.07, isGoal: false, onTarget: false, eventType: "Blocked",      isHome: true,  minute: 20, player: "B. White" },
            // Away (CPA): 4 shots, 2 on target, 0 goals, total xG = 0.42
            { x: 91, y: 36, xG: 0.18, isGoal: false, onTarget: true,  eventType: "AttemptSaved", isHome: false, minute: 9,  player: "E. Eze" },
            { x: 88, y: 28, xG: 0.11, isGoal: false, onTarget: true,  eventType: "AttemptSaved", isHome: false, minute: 21, player: "J. Mateta" },
            { x: 82, y: 44, xG: 0.08, isGoal: false, onTarget: false, eventType: "Miss",         isHome: false, minute: 14, player: "I. Sarr" },
            { x: 77, y: 33, xG: 0.05, isGoal: false, onTarget: false, eventType: "Blocked",      isHome: false, minute: 5,  player: "A. Wharton" }
          ]
          lins[mid] = {
            home: {
              formation: "4-3-3",
              players: [
                { name: "D. Raya", shirt: "22", rating: "7.2", goals: 0 },
                { name: "W. Saliba", shirt: "2", rating: "7.5", goals: 0 },
                { name: "Gabriel", shirt: "6", rating: "7.4", goals: 0 },
                { name: "D. Rice", shirt: "41", rating: "7.8", goals: 0 },
                { name: "M. Ødegaard", shirt: "8", rating: "8.1", goals: 0 },
                { name: "B. Saka", shirt: "7", rating: "8.6", goals: 1 }
              ]
            },
            away: {
              formation: "3-4-2-1",
              players: [
                { name: "D. Henderson", shirt: "1", rating: "6.9", goals: 0 },
                { name: "M. Guéhi", shirt: "6", rating: "6.8", goals: 0 },
                { name: "J. Andersen", shirt: "16", rating: "6.6", goals: 0 },
                { name: "A. Wharton", shirt: "20", rating: "7.1", goals: 0 },
                { name: "E. Eze", shirt: "10", rating: "7.3", goals: 0 },
                { name: "J. Mateta", shirt: "14", rating: "6.7", goals: 0 }
              ]
            }
          }
        }

        if (Fmt.sportFamily(sp) === "mlb" && m.status === "live") {
          m.liveTime = "▲7th"
          m.situation = {
            sport: "mlb",
            onFirst: false, onSecond: true, onThird: true,
            balls: 2, strikes: 1, outs: 1,
            pitcher: "G. Cole", pitcherSummary: "6.1 IP · 8 K",
            batter: "R. Devers", batterSummary: "2-3 · HR, 2 RBI",
            lastPlayText: "Devers doubles to deep right-center; Duran advances to third.",
            homeWinProb: 63.4, awayWinProb: 36.6
          }
        }

        if (Fmt.sportFamily(sp) === "nfl" && m.status === "live") {
          m.situation = {
            sport: "nfl",
            down: 2, distance: 6, yardLine: 86,
            downDistanceText: "2nd & 6",
            possessionTeamId: m.home.id, possessionText: "ATL 14",
            isRedZone: true,
            homeTimeouts: 3, awayTimeouts: 2,
            lastPlayText: "C. Williams pass short middle to D. Moore for 11 yds to ATL 14.",
            homeWinProb: 71.2, awayWinProb: 28.8
          }
        }

        if (sp === "nba") {
          lds[mid] = [
            { category: "PTS", player: "L. James", displayValue: "31 PTS" },
            { category: "REB", player: "A. Davis", displayValue: "13 REB" },
            { category: "AST", player: "J. Tatum", displayValue: "8 AST" }
          ]
        }
      }

      // Add form arrays to mock football standings for 5-dot form strips
      if (sp === "football" && mock.standings && mock.standings["Premier League"]) {
        var fForms = [
          ["W", "W", "D", "W", "W"], ["W", "W", "W", "D", "W"], ["W", "D", "W", "L", "W"],
          ["D", "W", "L", "W", "D"], ["W", "L", "W", "D", "L"], ["L", "D", "W", "L", "W"],
          ["L", "L", "D", "W", "L"], ["L", "D", "L", "L", "D"]
        ]
        var tbl = mock.standings["Premier League"]
        for (var ti = 0; ti < tbl.length; ti++) tbl[ti].form = fForms[ti % fForms.length]
      }

      if (sp === "f1") {
        // Use authentic real Grand Prix names in deterministic mock mode
        if (ms.length > 1) {
          ms[1].raceName = "Italian Grand Prix"
          ms[1].circuitName = "Autodromo Nazionale Monza"
          ms[1].locality = "Monza"
          ms[1].country = "Italy"
          ms[1].countryFlag = "it"
          ms[1].home.name = "Italian Grand Prix"
          ms[1].home.shortName = "Italian GP"
          ms[1].home.record = "Monza, Italy"
          ms[1].away.name = "Autodromo Nazionale Monza"
          ms[1].away.shortName = "Italy"
          ms[1].liveTime = "LAP 42"
        }
        if (ms.length > 2) {
          ms[2].raceName = "Austrian Grand Prix"
          ms[2].circuitName = "Red Bull Ring"
          ms[2].locality = "Spielberg"
          ms[2].country = "Austria"
          ms[2].countryFlag = "at"
          ms[2].home.name = "Austrian Grand Prix"
          ms[2].home.shortName = "Austrian GP"
          ms[2].home.record = "Spielberg, Austria"
          ms[2].away.name = "Red Bull Ring"
          ms[2].away.shortName = "Austria"
        }
      }

      snaps[sp] = {
        sport: sp,
        matches: ms,
        standings: mock.standings || {},
        broadcasts: bcasts,
        leaders: lds
      }
    }

    sportSnapshots = snaps
    matchBroadcasts = bcasts
    matchLeaders = lds
    matchEvents = evs
    matchStats = sts
    matchMomentum = moms
    matchShotmap = smaps
    matchLineup = lins
    matchDetails = dets
    matchForm = fms

    f1Live = {
      eventName: "Italian Grand Prix",
      circuitName: "Autodromo Nazionale Monza",
      isLive: true,
      activeSession: "RACE",
      lap: 42,
      totalLaps: 53,
      sessions: [
        { name: "Practice 1", shortName: "FP1", state: "post", detail: "DONE" },
        { name: "Practice 2", shortName: "FP2", state: "post", detail: "DONE" },
        { name: "Practice 3", shortName: "FP3", state: "post", detail: "DONE" },
        { name: "Qualifying", shortName: "QUALI", state: "post", detail: "NOR POLE" },
        { name: "Grand Prix", shortName: "RACE", state: "in", detail: "L42/53" }
      ],
      runningOrder: [
        { pos: 1, driverName: "Max Verstappen", shortName: "Verstappen", code: "VER", constructorId: "red_bull", constructorName: "Red Bull Racing", gap: "LDR" },
        { pos: 2, driverName: "Lando Norris", shortName: "Norris", code: "NOR", constructorId: "mclaren", constructorName: "McLaren", gap: "+1.4s" },
        { pos: 3, driverName: "Charles Leclerc", shortName: "Leclerc", code: "LEC", constructorId: "ferrari", constructorName: "Ferrari", gap: "+3.8s" },
        { pos: 4, driverName: "Oscar Piastri", shortName: "Piastri", code: "PIA", constructorId: "mclaren", constructorName: "McLaren", gap: "+6.2s" },
        { pos: 5, driverName: "Lewis Hamilton", shortName: "Hamilton", code: "HAM", constructorId: "ferrari", constructorName: "Ferrari", gap: "+9.5s" },
        { pos: 6, driverName: "George Russell", shortName: "Russell", code: "RUS", constructorId: "mercedes", constructorName: "Mercedes", gap: "+12.1s" },
        { pos: 7, driverName: "Kimi Antonelli", shortName: "Antonelli", code: "ANT", constructorId: "mercedes", constructorName: "Mercedes", gap: "+15.4s" },
        { pos: 8, driverName: "Carlos Sainz", shortName: "Sainz", code: "SAI", constructorId: "williams", constructorName: "Williams", gap: "+18.9s" }
      ]
    }
    f1Stints = [
      { code: "VER", stints: [{ compound: "M", lapStart: 1, lapEnd: 22 }, { compound: "H", lapStart: 23, lapEnd: 42 }] },
      { code: "NOR", stints: [{ compound: "M", lapStart: 1, lapEnd: 19 }, { compound: "H", lapStart: 20, lapEnd: 42 }] },
      { code: "LEC", stints: [{ compound: "S", lapStart: 1, lapEnd: 14 }, { compound: "M", lapStart: 15, lapEnd: 35 }, { compound: "S", lapStart: 36, lapEnd: 42 }] },
      { code: "PIA", stints: [{ compound: "M", lapStart: 1, lapEnd: 24 }, { compound: "H", lapStart: 25, lapEnd: 42 }] }
    ]
    f1Podium = [
      { pos: 1, driverName: "Max Verstappen", code: "VER", constructorName: "Red Bull Racing", time: "1:14:28.120", points: "25" },
      { pos: 2, driverName: "Lando Norris", code: "NOR", constructorName: "McLaren", time: "+1.418s", points: "18" },
      { pos: 3, driverName: "Charles Leclerc", code: "LEC", constructorName: "Ferrari", time: "+3.810s", points: "15" }
    ]
    f1Pole = { driverName: "Lando Norris", code: "NOR", constructorName: "McLaren", lapTime: "1:19.327" }

    leagueNews = [
      {
        headline: "Title Race Tightens Across Europe & North America This Weekend",
        description: "Key matchups in London, Lisbon, Monza, and Boston headline a packed broadcast slate.",
        published: new Date(now - 3600000 * 2).toISOString(),
        url: "https://www.espn.com"
      },
      {
        headline: "Tactical Breakdown: High-Press Midfields & Tire Degradation Strategy",
        description: "How pressing triggers and one-stop Monza strategies are deciding tight margins.",
        published: new Date(now - 3600000 * 5).toISOString(),
        url: "https://www.espn.com"
      }
    ]

    var activeSnap = snaps[activeSport] || snaps.football
    allMatches = activeSnap.matches
    standingsMap = activeSnap.standings
    lastUpdated = new Date()
    loadedFromCache = false
    loading = false
    notificationBaselinePending = false
    ensureStandingsSelection()
    scheduleNextPoll()
  }

  // ---- Notifications & Anti-Spoiler Diffing -------------------------------
  function checkNotifications(sport) {
    notificationBaselinePending = false
    if (followedSports.indexOf(sport) === -1) return
    var snap = sportSnapshots[sport] || {}
    var hideScores = antiSpoiler || spoilerWindowHours > 0
    // The first look at a game only records it, so nothing fires at startup.
    var diff = Model.diffMatchNotifications(snap.matches, lastSeenMatches[sport], {
      activeSport: sport,
      favoriteIds: (savedState[sport] || {}).teamIds || [],
      antiSpoiler: hideScores,
      nowMs: Date.now()
    })
    lastSeenMatches[sport] = diff.nextSeen
    for (var i = 0; i < diff.notifications.length; i++) {
      var a = diff.notifications[i]
      if (enableNotifications) {
        sendWorkerRequest("notify", {
          title: a.title || "OmaSports",
          body: Model.escapeNotificationMarkup(a.body),
          urgency: a.urgency || "normal"
        })
      }
      if (!hideScores && a.kind === "score" && a.matchId) {
        scoreFlashMatchId = String(a.matchId)
        scoreFlashLabel = String(a.title || "SCORE!")
        flashResetTimer.restart()
      }
    }
  }

  Timer {
    id: flashResetTimer
    interval: 4500
    repeat: false
    onTriggered: {
      root.scoreFlashMatchId = ""
      root.scoreFlashLabel = ""
    }
  }

  // ---- Polling Scheduler --------------------------------------------------
  Timer {
    id: refreshTimer
    interval: 60000
    repeat: false
    onTriggered: root.startRound()
  }

  Timer {
    id: tickerRotateTimer
    interval: 7500
    repeat: true
    running: root.showBarTicker && root.followedLiveMatches.length > 1
    onTriggered: root.tickerRotateIndex = (root.tickerRotateIndex + 1) % Math.max(1, root.followedLiveMatches.length)
  }

  function scheduleNextPoll() {
    if (!monitoringAllowed()) {
      refreshTimer.stop()
      return
    }
    if (mockMode) {
      refreshTimer.interval = 60000
      refreshTimer.restart()
      return
    }
    var now = Date.now()
    var next = Infinity
    var list = trackedSports()
    for (var i = 0; i < list.length; i++) {
      if (!inflightSports[list[i]]) next = Math.min(next, sportDueAt(list[i], now))
    }
    if (!isFinite(next)) next = now + 60000   // every sport is loading; its reply reschedules
    refreshTimer.interval = Math.max(1000, next - now)
    refreshTimer.restart()
  }

  // ---- Actions & Controls -------------------------------------------------
  function switchSport(name) {
    var s = String(name || "").toLowerCase()
    if (s === "matchday") {
      matchdayMode = true
      showingSettings = false
      if (!mockMode && monitoringAllowed()) startRound()
      return
    }
    if (enabledSports.indexOf(s) === -1) return
    matchdayMode = false
    showingSettings = false
    activeSport = s
    showActiveSport()
  }

  // Load the newly selected sport's own data; never leave another sport's rows up.
  function showActiveSport() {
    syncSportSelectionFromState(activeSport)
    var snap = sportSnapshots[activeSport] || {}
    allMatches = snap.matches || []
    standingsMap = snap.standings || {}
    leagueNews = snap.news || (mockMode ? leagueNews : [])
    errorMessage = ""
    ensureStandingsSelection()
    persistState()
    updateLoading()
    if (leagueNews.length === 0) delete sportFetchedAt[activeSport]   // background fetches skip news
    if (activeSport === "football" && featuredMatch) fetchMatchDetail(featuredMatch.id, featuredMatch.pageUrl, false)
    hydrateActiveSnapshotThenRefresh()
  }

  function setSportEnabled(sport, on) {
    var list = enabledSports.slice()
    var idx = list.indexOf(sport)
    if (Fmt.SPORT_ORDER.indexOf(sport) === -1 || (idx !== -1) === on) return
    if (on) list.push(sport)
    else if (list.length > 1) list.splice(idx, 1)
    else return   // at least one sport stays on
    savedState = Object.assign({}, savedState, { enabledSports: Model.normalizeEnabledSports(list) })
    if (enabledSports.indexOf(activeSport) === -1) {
      activeSport = enabledSports[0]
      showActiveSport()
    } else {
      persistState()
      if (on && !mockMode) startRound()
    }
  }

  function cycleSport(delta) {
    var ring = ["matchday"].concat(enabledSports)
    var cur = matchdayMode ? "matchday" : activeSport
    var idx = ring.indexOf(cur)
    if (idx < 0) idx = 0
    var nextIdx = (idx + delta + ring.length) % ring.length
    switchSport(ring[nextIdx])
  }

  function refresh() {
    if (mockMode) finishMockRound()
    else {
      failedLogoKeys = ({})
      startRound(true)
    }
  }

  function toggleSpoiler() {
    antiSpoiler = !antiSpoiler
    if (antiSpoiler) revealedMatchIds = ({})
    persistState()
  }

  function setHudVisible(visible) {
    var next = Boolean(visible)
    if (!next && hudActiveMatch && hudActiveMatch.id) hudDismissedMatchId = String(hudActiveMatch.id)
    else if (next) hudDismissedMatchId = ""
    hudVisible = next
  }

  function toggleHud() {
    setHudVisible(!hudVisible)
  }

  function nextHudMatch() {
    if (hudMatches.length > 1) hudCarouselIndex = (hudCarouselIndex + 1) % hudMatches.length
  }

  function prevHudMatch() {
    if (hudMatches.length > 1) hudCarouselIndex = (hudCarouselIndex - 1 + hudMatches.length) % hudMatches.length
  }

  function pinMatchToHud(matchId) {
    var id = String(matchId || "")
    for (var i = 0; i < hudMatches.length; i++) {
      if (String(hudMatches[i].id) === id) {
        hudCarouselIndex = i
        break
      }
    }
    setHudVisible(true)
  }

  function togglePalette() {
    paletteVisible = !paletteVisible
  }

  function toggleFollowTeam(sport, teamId) {
    var s = String(sport || activeSport)
    var tid = String(teamId || "")
    if (!tid) return
    var cfg = Object.assign({}, savedState[s] || {})
    var ids = Array.isArray(cfg.teamIds) ? cfg.teamIds.slice() : []
    var idx = ids.indexOf(tid)
    if (idx >= 0) ids.splice(idx, 1)
    else ids.push(tid)
    cfg.teamIds = ids
    var next = Object.assign({}, savedState)
    next[s] = cfg
    savedState = next
    if (s === activeSport) selectedTeamIds = ids
    persistState()
    if (mockMode) return
    if (s === "football") delete sportFetchedAt.football   // team pages are fetched per team
    startRound()
  }

  function toggleFollowLeague(leagueId) {
    var lid = String(leagueId || "")
    if (!lid) return
    var ids = selectedLeagueIds.slice()
    var idx = ids.indexOf(lid)
    if (idx >= 0) {
      if (ids.length > 1) ids.splice(idx, 1)
    } else {
      ids.push(lid)
    }
    selectedLeagueIds = ids
    persistState()
    if (activeSport === "football") refresh()
  }

  function openMatchExternal(match) {
    if (!match) return
    var bc = match.broadcast || matchBroadcasts[match.id] || ""
    var customUrl = bc && broadcastUrls[bc] ? String(broadcastUrls[bc]) : ""
    var url = customUrl || Model.matchExternalUrl(match)
    if (url && url.indexOf("https://") === 0) {
      sendWorkerRequest("open-url", { url: url })
    }
  }

  function openExternalUrl(url) {
    var u = String(url || "").trim()
    if (u.indexOf("https://") === 0) {
      sendWorkerRequest("open-url", { url: u })
    }
  }

  function exportMatchIcs(match) {
    if (!match) return
    var title = match.sport === "f1"
      ? (match.raceName || "Formula 1 Grand Prix")
      : ((match.home ? match.home.name : "Home") + " vs " + (match.away ? match.away.name : "Away"))
    sendWorkerRequest("export-ics", {
      eventId: String(match.id || "match"),
      title: title,
      startIso: String(match.time || new Date().toISOString()),
      durationMinutes: ["mlb", "nfl"].indexOf(Fmt.sportFamily(match.sport)) !== -1 ? 180 : 120,
      location: String(match.venue || match.circuitName || ""),
      description: String(match.leagueName || Fmt.sportLabel(match.sport))
    }, function(resp) {
      if (resp && resp.ok && resp.data && resp.data.path) {
        lastExportedIcsPath = String(resp.data.path)
        statusBannerText = "Exported .ics calendar file"
        bannerClearTimer.restart()
      }
    })
  }

  Timer {
    id: bannerClearTimer
    interval: 3500
    repeat: false
    onTriggered: root.statusBannerText = ""
  }

  function diagnosticInfo() {
    return Diagnostics.build({
      pluginVersion: pluginVersion,
      sport: matchdayMode ? "matchday" : activeSport,
      provider: activeSport === "football" ? "FotMob" : (activeSport === "f1" ? "ESPN/Jolpica/OpenF1" : "ESPN"),
      opened: panelOpened,
      mock: mockMode,
      qtVersion: Qt.version,
      platform: Qt.platform.os,
      loading: loading,
      hasData: allMatches.length > 0,
      fetchedOnce: lastUpdated.getTime() > 0,
      loadedFromCache: loadedFromCache,
      lastUpdatedMs: lastUpdated.getTime(),
      errorMessage: errorMessage,
      failedSources: failedLeagues.length,
      knownCrests: Object.keys(knownLogoKeys).length,
      backgroundUpdates: backgroundUpdates,
      showBarTicker: showBarTicker,
      showSpotlight: showSpotlight,
      showNewsWire: showNewsWire,
      antiSpoiler: antiSpoiler,
      enableNotifications: enableNotifications
    })
  }

  function copyDiagnosticInfo() {
    var text = diagnosticInfo()
    Quickshell.clipboardText = text
    statusBannerText = "Diagnostics copied"
    bannerClearTimer.restart()
    return text
  }

  function ipcThrottle() {
    var now = Date.now()
    if (now - lastIpcMutationMs < 200) return false
    lastIpcMutationMs = now
    return true
  }

  // ---- IpcHandler (preserves 100% of v1.5 IPC + adds v2.0 commands) -------
  IpcHandler {
    target: "calavan.omasports"

    function open(): void { if (root.activePanel && root.activePanel.openFromHotkey) root.activePanel.openFromHotkey(); else if (root.activePanel) root.activePanel.open() }
    function close(): void { if (root.activePanel) root.activePanel.close() }
    function show(): void { if (root.activePanel && root.activePanel.openFromHotkey) root.activePanel.openFromHotkey(); else if (root.activePanel) root.activePanel.open() }
    function hide(): void { if (root.activePanel) root.activePanel.close() }
    function toggle(): void { if (root.activePanel) root.activePanel.toggle() }
    function refresh(): void { if (root.ipcThrottle()) root.refresh() }
    function toggleSpoiler(): void { if (root.ipcThrottle()) root.toggleSpoiler() }
    function toggleHud(): void { if (root.ipcThrottle()) root.toggleHud() }
    function hud(): void { root.toggleHud() }
    function getHudVisible(): bool { return root.hudVisible }
    function setHudVisible(v: bool): void { root.setHudVisible(v) }
    function palette(): void { root.togglePalette() }
    function togglePalette(): void { root.togglePalette() }
    function matchday(): void { root.switchSport("matchday") }
    function setMatchday(enabled: bool): void { root.matchdayMode = enabled }
    function setMatchdayFilter(filterName: string): void { root.matchdayFilter = filterName }
    function setSubTab(name: string): void { root.activePitchSubTab = name; root.activeF1SubTab = name }
    function setSpoilerWindow(hours: int): void { root.spoilerWindowHours = Math.max(0, hours); root.persistState() }
    function toggleBackgroundUpdates(): void { if (root.ipcThrottle()) { root.backgroundUpdates = !root.backgroundUpdates; root.persistState(); root.reconcileMonitoring() } }
    function toggleBarTicker(): void { if (root.ipcThrottle()) { root.showBarTicker = !root.showBarTicker; root.persistState() } }
    function toggleSpotlight(): void { if (root.ipcThrottle()) { root.showSpotlight = !root.showSpotlight; root.persistState() } }
    function toggleNewsWire(): void { if (root.ipcThrottle()) { root.showNewsWire = !root.showNewsWire; root.persistState() } }
    function setNotifications(enabled: bool): void { root.enableNotifications = enabled; root.persistState() }
    function setMockMode(enabled: bool): void { root.mockModeOverride = enabled; if (enabled) root.finishMockRound(); else root.startRound(true) }
    function sport(name: string): void { if (root.ipcThrottle()) root.switchSport(name) }
    function setSuppressFocus(suppress: bool): void { root.suppressFocus = suppress }
    function setTargetScreen(screenName: string): void { root.targetScreenName = screenName }
    function setEnabledSports(csv: string): void {
      var want = Model.normalizeEnabledSports(csv.split(","))
      for (var i = 0; i < want.length; i++) root.setSportEnabled(want[i], true)
      var have = root.enabledSports.slice()
      for (var j = 0; j < have.length; j++) if (want.indexOf(have[j]) === -1) root.setSportEnabled(have[j], false)
    }
    function getEnabledSports(): string { return root.enabledSports.join(",") }
    function getActiveSport(): string { return root.matchdayMode ? "matchday" : root.activeSport }
    function getMockMode(): bool { return root.mockMode }
    function getPanelGeometry(): string { return root.activePanel && root.activePanel.getPanelGeometry ? root.activePanel.getPanelGeometry() : "{}" }
    function getUiRevision(): string { return "native-ui-20261008-v4" }
    function getSpotlightDetails(): bool { return root.spotlightExpanded }
    function setSpotlightDetails(expanded: bool): void { root.spotlightExpanded = expanded }
    function getRecentExpanded(): bool { return root.recentExpanded }
    function setRecentExpanded(expanded: bool): void { root.recentExpanded = expanded }
    function getRoute(): string {
      if (root.showingSettings) return "settings"
      if (root.tabIndex === 1) return "live"
      if (root.tabIndex === 2) return "standings"
      return "fixtures"
    }
    function getAntiSpoiler(): bool { return root.antiSpoiler }
    function getNotifications(): bool { return root.enableNotifications }
    function getBackgroundUpdates(): bool { return root.backgroundUpdates }
    function getBarTicker(): bool { return root.showBarTicker }
    function getSpotlight(): bool { return root.showSpotlight }
    function getNewsWire(): bool { return root.showNewsWire }
    function getSuppressFocus(): bool { return root.suppressFocus }
    function getTargetScreen(): string { return root.targetScreenName }
    function getOpened(): bool { return root.panelOpened }
    function getDiagnostics(): string { return root.diagnosticInfo() }
    function copyDiagnostics(): void { root.copyDiagnosticInfo() }
    function testNotification(): void { root.sendWorkerRequest("notify", { title: "OmaSports", body: "Live score notifications are active.", urgency: "normal" }) }
    function getScheduleSection(): string { return root.scheduleSubSection }
    function scheduleSection(sub: string): void {
      root.showingSettings = false
      root.tabIndex = 0
      root.scheduleSubSection = String(sub || "all")
    }
    function route(tabName: string): void {
      var t = String(tabName || "fixtures").toLowerCase()
      if (root.activePanel && !root.activePanel.opened) root.activePanel.open()
      if (t === "settings") { root.showingSettings = true; return }
      root.showingSettings = false
      if (t === "live") root.tabIndex = 1
      else if (t === "standings") root.tabIndex = 2
      else if (t === "news") root.tabIndex = 3
      else { root.tabIndex = 0; if (t === "results") root.scheduleSubSection = "recent" }
    }
    function exportIcs(): string {
      if (root.featuredMatch) root.exportMatchIcs(root.featuredMatch)
      return root.lastExportedIcsPath
    }
    function testMonitoringState(): string {
      return JSON.stringify({
        serial: root.requestSerial,
        loading: root.loading,
        baselinePending: root.notificationBaselinePending,
        polling: refreshTimer.running,
        retries: false
      })
    }
    function testMoveCursor(steps: int): void { if (root.activePanel) root.activePanel.testMoveCursor(steps) }
    function testViewState(): string { return root.activePanel ? root.activePanel.testViewState() : "{}" }
    function testSelectStandings(name: string): void { root.selectStandingsGroup(name) }
    function testPausedCallbacks(): void { if (root.monitoringAllowed()) root.startRound(true) }
  }

  // ---- Lazy Overlay Surfaces (Zero idle cost; fixes Omarchy 4.5 summon!) --
  Loader {
    id: hudLoader
    active: root.hudVisible
    source: Qt.resolvedUrl("components/MatchdayHud.qml")
    onLoaded: {
      if (item) item.service = root
    }
  }

  Loader {
    id: paletteLoader
    active: root.paletteVisible
    source: Qt.resolvedUrl("components/CommandPalette.qml")
    onLoaded: {
      if (item) item.service = root
    }
  }

  Component.onCompleted: {
    Store.registerService(root)
    workerProc.running = true
    loadState()
  }

  Component.onDestruction: {
    shuttingDown = true
    refreshTimer.stop()
    if (workerProc.running) {
      try { workerProc.write('{"id":0,"op":"shutdown"}\n') } catch (e) {}
    }
    Store.unregisterService(root)
  }
}
