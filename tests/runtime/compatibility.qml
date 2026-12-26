import QtQuick
import Quickshell
import qs.Commons as Commons
import "sports" as Sports
import "sports/views" as Views
import "sports/components" as Components

ShellRoot {
  id: root
  property var race: ({
    id: "race", sport: "f1", status: "finished", time: "2026-11-01T14:00:00Z",
    raceName: "Test Grand Prix", circuitName: "Test Circuit", locality: "Test City",
    home: { id: "race", name: "Test Grand Prix", shortName: "Test GP" },
    away: { id: "", name: "", shortName: "" },
    winner: { code: "SEC", familyName: "Secret", driverName: "Secret Driver", constructorName: "Secret Team" },
    sessions: [{ shortName: "Race", name: "Race", time: "2026-11-01T14:00:00Z" }]
  })
  property bool revealed: false

  function check(ok, message) {
    if (!ok) throw new Error("COMPAT_FAIL: " + message)
  }
  function visit(item, fn) {
    fn(item)
    const children = item.children || []
    for (let i = 0; i < children.length; i++) visit(children[i], fn)
  }
  function visibleText(item) {
    if (item.visible === false) return ""
    let result = typeof item.text === "string" ? item.text + " " : ""
    const children = item.children || []
    for (let i = 0; i < children.length; i++) result += visibleText(children[i])
    return result
  }

  // Just what the components read from the service.
  QtObject {
    id: service
    property string activeSport: "f1"
    property bool showSpotlight: false
    property var featuredMatch: null
    property var allMatches: []
    property var leagueNews: [{ headline: '<img src="https://example.invalid/tracker">', description: "<b>Literal</b>", url: "" }]
    property var knownLogoKeys: ({})
    property var savedState: ({})
    property var f1Live: ({})
    property var f1Stints: []
    property var selectedTeamIds: []
    property string activeF1SubTab: "tower"
    property string activePitchSubTab: "overview"
    property var matchBroadcasts: ({})
    property var matchDetails: ({})
    property var matchEvents: ({})
    property var matchLeaders: ({})
    property var matchLineup: ({})
    property var matchMomentum: ({})
    property var matchShotmap: ({})
    property var matchStats: ({})
    function fetchMatchDetail(id) {}
    property bool reduceMotion: true
    property bool antiSpoiler: true
    property bool showingSettings: false
    property bool spotlightExpanded: true
    property bool loading: false
    property string scheduleSubSection: "all"
    function isMatchScoreHidden(match) { return !root.revealed }
  }

  Item {
    width: 600
    height: 1200
    Views.FixturesView { id: news; width: 600; height: 400; newsOnly: true; service: service }
    Sports.TeamCrest {
      id: crest
      source: "https://images.fotmob.com/image_resources/logo/teamlogo/9825.png"
      teamId: "9825"
      teamName: "Arsenal"
    }
    Components.MatchRow { id: row; width: 600; service: service; match: root.race; expanded: true }
    Components.MatchSpotlight { id: spotlight; width: 600; service: service; match: root.race; expanded: true }
  }

  Timer {
    interval: 250
    running: true
    onTriggered: {
      try {
        let literalFound = false
        root.visit(news, function(item) {
          if (typeof item.text === "string" && item.text.indexOf("<img") !== -1) {
            literalFound = true
            root.check(item.textFormat === Text.PlainText, "headline interpreted as rich text")
          }
        })
        root.check(literalFound, "headline delegate did not load")
        root.visit(crest, function(item) {
          if (item.status !== undefined && item.source !== undefined)
            root.check(!/^https?:/.test(String(item.source)), "crest bypasses cache helper")
        })
        root.check(crest.localCachePath === "", "cold cache must use the monogram")
        crest.knownLogoKeys = ({"football-9825": true})
        root.check(crest.localCachePath.indexOf("football-9825.png") !== -1, "cache publication did not reach the crest")
        for (const item of [row, spotlight]) {
          const hidden = root.visibleText(item)
          root.check(hidden.length > 0, "component is empty")
          root.check(hidden.indexOf("Secret") === -1 && hidden.indexOf("SEC") === -1, "hidden F1 result leaked: " + hidden)
        }
        root.revealed = true
        Qt.callLater(function() {
          try {
            root.check(/SEC|Secret/.test(root.visibleText(row)), "explicit reveal did not show the winner")
            cacheCheck.start()
          } catch (error) { console.error(String(error)); Qt.quit() }
        })
      } catch (error) {
        console.error(String(error))
        Qt.quit()
      }
    }
  }
  Timer {
    id: cacheCheck
    interval: 200
    onTriggered: {
      try {
        let ready = false
        root.visit(crest, function(item) {
          if (item.status !== undefined && item.source !== undefined && item.status === Image.Ready) ready = true
        })
        root.check(ready, "published local crest did not load")
        console.log("COMPAT_PASS")
      } catch (error) { console.error(String(error)) }
      Qt.quit()
    }
  }
}
