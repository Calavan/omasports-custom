import QtQuick
import Quickshell
import "sports" as Sports

// Drives the real Service.qml against tests/runtime/fake-worker.py.
ShellRoot {
  Sports.Service { id: svc }

  QtObject { id: fakePanel; property bool opened: false; function open() {} }

  property int step: 0
  function check(ok, what) { if (!ok) { console.log("RUNTIME_FAIL " + what); Qt.quit() } }

  Timer {
    interval: 100; running: true; repeat: true
    property int waited: 0
    // Move on as soon as a step's condition holds; give up after 6 s.
    function waitFor(ok, what) {
      if (ok) { waited = 0; step++; return true }
      if (++waited > 60) check(false, "timed out: " + what)
      return false
    }
    onTriggered: {
      if (step === 0) {
        if (!waitFor(svc.stateLoaded && Object.keys(svc.sportSnapshots).length >= 3, "first round")) return
        check(svc.enabledSports.join() === "nfl,nba,football,ncaaf", "enabled sports: " + svc.enabledSports)
        check(!!svc.sportSnapshots.nba && !!svc.sportSnapshots.ncaaf, "followed sports are fetched while another is selected")
        check(svc.reduceMotion === true, "1.x reducedMotion setting was dropped")
        check(svc.featuredMatch && svc.featuredMatch.id === "ncaaf-followed", "featured game must be the followed team's")
        check(svc.standingsGroup === "Southeastern Conference", "standings must open on the followed conference: " + svc.standingsGroup)
        svc.refresh()                             // second scripted scores
      } else if (step === 1) {
        if (!waitFor(svc.scoreFlashMatchId === "ncaaf-followed", "score alert")) return
        check(svc.followedLiveMatches.length === 3 && !!svc.barTickerMatch, "the bar ticker must cover every followed sport")
        svc.activePanel = fakePanel
        svc.switchSport("mlb")
        check(svc.activeSport === "ncaaf", "a disabled sport must not open")
        svc.selectStandingsGroup("Big 12 Conference")
        svc.switchSport("nba")
        check(svc.activeSport === "nba" && svc.allMatches.length === 1, "nba selected")
        svc.switchSport("ncaaf")
        check(svc.standingsGroup === "Big 12 Conference", "chosen conference was lost: " + svc.standingsGroup)
        svc.setSportEnabled("ncaaf", false)
        check(svc.activeSport === "nfl", "disabling the open sport must move to an enabled one")
        check(svc.savedState.ncaaf.teamIds.join() === "251", "disabling a sport must keep its teams")
        svc.setSportEnabled("ncaaf", true)
        svc.switchSport("ncaaf")
        svc.sendWorkerRequest("crash", {})        // the worker dies mid-request
        svc.inflightSports = ({}); svc.fetchSport("nba", true)
      } else if (step === 2) {
        if (!waitFor(!svc.inflightSports.nba && svc.sportFetchedAt.nba > 0 && svc.workerReady, "recovery after a worker crash")) return
        check(svc.sportSnapshots.nba.matches.length === 1, "scores must survive a worker crash")
        check(svc.diagnosticInfo().indexOf("OmaSports diagnostics") === 0, "diagnostics")
        svc.sendWorkerRequest("offline", {}, function() { svc.refresh() })
      } else if (step === 3) {
        if (!waitFor(svc.errorMessage !== "", "offline error")) return
        check(svc.allMatches.length === 2, "scores must stay up while offline")
        console.log("RUNTIME_PASS")
        Qt.quit()
      }
    }
  }
}
