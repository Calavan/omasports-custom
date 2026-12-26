import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import "../stores/Formatters.js" as Fmt
import "../components"
import ".."

// Panel header.
// Row 1: Matchday, then every enabled sport in a PRO and a COLLEGE group. One click each.
// Row 2: Matchday filter or sport tabs, then spoiler, HUD, refresh and settings.
ColumnLayout {
  id: root

  property var service: null
  property bool twoColumn: true

  Theme { id: theme; userReduceMotion: !!(root.service && root.service.reduceMotion) }

  readonly property bool isMatchday: !!(root.service && root.service.matchdayMode)
  readonly property bool isSettings: !!(root.service && root.service.showingSettings)
  readonly property string activeSport: root.service ? root.service.activeSport : "football"
  readonly property int tabIndex: root.service ? root.service.tabIndex : 0

  spacing: 0

  // ---- ROW 1: [Matchday] PRO … | COLLEGE … --------------------------------
  // One line when it fits. Otherwise COLLEGE moves to a second line, and a
  // group too wide for the panel wraps inside itself.
  Flow {
    id: sportBar
    Layout.fillWidth: true
    Layout.topMargin: Style.space(6)
    Layout.bottomMargin: Style.space(4)
    spacing: Style.space(6)

    readonly property bool grouped: proFlow.sports.length > 0 && collegeFlow.sports.length > 0
    readonly property bool showLabels: root.twoColumn

    Flow {
      id: proFlow
      readonly property var sports: Fmt.enabledSports(root.service ? root.service.savedState : null, Fmt.PRO_SPORTS)
      width: Math.min(sportBar.width, proMeasure.implicitWidth)
      spacing: Style.space(2)

      // [★ Matchday] pill
      Rectangle {
        id: mdPill
        readonly property bool selected: root.isMatchday && !root.isSettings
        readonly property int liveN: root.service ? root.service.followedLiveMatches.length : 0
        implicitHeight: Style.space(26)
        implicitWidth: mdRow.implicitWidth + Style.space(12)
        radius: theme.subtleRadius(6)
        color: mdPill.selected ? Util.alpha(Commons.Color.accent, 0.20) : (mdMa.containsMouse ? theme.elevatedColor : theme.surfaceColor)
        border.width: mdPill.selected ? 1 : 0
        border.color: Util.alpha(Commons.Color.accent, 0.55)

        Row {
          id: mdRow; anchors.centerIn: parent; spacing: Style.space(4)
          VectorIcon { name: "matchday"; iconSize: Style.space(12); color: mdPill.selected ? Commons.Color.accent : theme.mutedText; anchors.verticalCenter: parent.verticalCenter }
          PlainText {
            visible: root.twoColumn
            text: "Matchday"
            color: mdPill.selected ? Commons.Color.accent : Commons.Color.foreground
            font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: mdPill.selected
            anchors.verticalCenter: parent.verticalCenter
          }
          Rectangle {
            visible: mdPill.liveN > 0
            width: Style.space(5); height: Style.space(5); radius: width / 2
            color: theme.liveColor
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        MouseArea {
          id: mdMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
          onClicked: if (root.service) root.service.switchSport("matchday")
        }
      }

      GroupLabel { visible: sportBar.grouped; text: "PRO" }
      Repeater {
        model: proFlow.sports
        delegate: SportPill {
          required property string modelData
          service: root.service
          sport: modelData
          showLabel: sportBar.showLabels
          selected: !root.isMatchday && root.activeSport === modelData
        }
      }
    }

    Flow {
      id: collegeFlow
      readonly property var sports: Fmt.enabledSports(root.service ? root.service.savedState : null, Fmt.COLLEGE_SPORTS)
      visible: sports.length > 0
      width: Math.min(sportBar.width, collegeMeasure.implicitWidth)
      spacing: Style.space(2)

      Rectangle {
        // Divider, only while both groups share a line
        visible: sportBar.grouped && collegeFlow.x > 0
        width: 1; height: Style.space(26)
        color: theme.hairlineColor
      }
      GroupLabel { text: "COLLEGE" }
      Repeater {
        model: collegeFlow.sports
        delegate: SportPill {
          required property string modelData
          service: root.service
          sport: modelData
          showLabel: sportBar.showLabels
          selected: !root.isMatchday && root.activeSport === modelData
        }
      }
    }
  }

  // Unwrapped widths of the two groups. A Flow cannot report its own.
  GroupMeasure { id: proMeasure; flow: proFlow }
  GroupMeasure { id: collegeMeasure; flow: collegeFlow }

  component GroupLabel: Item {
    property alias text: groupText.text
    implicitWidth: groupText.implicitWidth + Style.space(8)
    implicitHeight: Style.space(26)
    PlainText {
      id: groupText
      anchors.centerIn: parent
      color: theme.subtleText
      font.family: Style.font.family; font.pixelSize: Math.max(8, Style.font.caption - 2); font.bold: true
    }
  }

  component GroupMeasure: QtObject {
    property var flow
    readonly property real implicitWidth: {
      var total = 0
      var kids = flow ? flow.children : []
      for (var i = 0; i < kids.length; i++) {
        if (kids[i].visible && kids[i].width > 0) total += kids[i].width + flow.spacing
      }
      return Math.ceil(total)
    }
  }

  // ---- ROW 2 (30px): Matchday filter or sport tabs, then the action icons --
  RowLayout {
    Layout.fillWidth: true
    spacing: Style.space(6)

    Item {
      Layout.fillWidth: true
      implicitHeight: Style.space(30)

      PlainText {
        visible: root.isSettings
        anchors.verticalCenter: parent.verticalCenter
        text: "Settings · " + Fmt.sportLabel(root.activeSport)
        color: Commons.Color.foreground
        font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; font.bold: true
      }

      // Mode A: Matchday segmented filter + [+ Follow]
      RowLayout {
        visible: root.isMatchday && !root.isSettings
        anchors.fill: parent
        spacing: Style.space(4)

        Repeater {
          model: [
            { id: "all", label: "All" },
            { id: "live", label: "Live" },
            { id: "today", label: "Today" },
            { id: "upcoming", label: "Upcoming" },
            { id: "results", label: "Results" }
          ]
          delegate: Rectangle {
            required property var modelData
            readonly property bool active: root.service && root.service.matchdayFilter === modelData.id
            implicitHeight: Style.space(22)
            implicitWidth: fLbl.implicitWidth + Style.space(12)
            radius: 4
            color: active ? theme.elevatedColor : "transparent"

            PlainText {
              id: fLbl; anchors.centerIn: parent
              text: modelData.label
              color: active ? Commons.Color.accent : theme.mutedText
              font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: active
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.service) root.service.matchdayFilter = modelData.id }
          }
        }

        Item { Layout.fillWidth: true }

        // [+ Follow] shortcut to Settings
        Rectangle {
          implicitHeight: Style.space(22); implicitWidth: folRow.implicitWidth + Style.space(10)
          radius: 4; color: theme.surfaceColor; border.width: 1; border.color: theme.hairlineColor
          Row {
            id: folRow; anchors.centerIn: parent; spacing: Style.space(4)
            VectorIcon { name: "plus"; iconSize: Style.space(10); color: Commons.Color.accent; anchors.verticalCenter: parent.verticalCenter }
            PlainText { text: "Follow"; color: Commons.Color.foreground; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
          }
          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.service) root.service.showingSettings = true }
        }
      }

      // Mode B: Single-Sport clean underline tab bar (Schedule | Live (N) | Standings | News)
      RowLayout {
        visible: !root.isMatchday && !root.isSettings
        anchors.fill: parent
        spacing: Style.space(14)

        Repeater {
          model: [
            { idx: 0, label: "Schedule" },
            { idx: 1, label: "Live" },
            { idx: 2, label: "Standings" },
            { idx: 3, label: "News" }
          ]
          delegate: Item {
            required property var modelData
            readonly property bool active: root.tabIndex === modelData.idx
            readonly property int liveN: (modelData.idx === 1 && root.service) ? root.service.activeSportLiveMatches.length : 0
            implicitWidth: tabTxt.implicitWidth + Style.space(4)
            Layout.fillHeight: true

            PlainText {
              id: tabTxt
              anchors.centerIn: parent
              text: modelData.idx === 1 && liveN > 0 ? ("Live (" + liveN + ")") : modelData.label
              color: active ? Commons.Color.foreground : theme.mutedText
              font.family: Style.font.family; font.pixelSize: Style.font.bodySmall; font.bold: active
              font.features: theme.tnumFeatures
            }

            Rectangle {
              visible: active
              anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
              height: 2; radius: 1
              color: Commons.Color.accent
            }

            MouseArea {
              anchors.fill: parent; cursorShape: Qt.PointingHandCursor
              onClicked: if (root.service) { root.service.tabIndex = modelData.idx; root.service.showingSettings = false }
            }
          }
        }

        Item { Layout.fillWidth: true }

        // Quick command palette search trigger (/)
        Rectangle {
          implicitHeight: Style.space(22); implicitWidth: srchRow.implicitWidth + Style.space(10)
          radius: 4; color: theme.surfaceColor
          Row {
            id: srchRow; anchors.centerIn: parent; spacing: Style.space(4)
            VectorIcon { name: "search"; iconSize: Style.space(10); color: theme.mutedText; anchors.verticalCenter: parent.verticalCenter }
            PlainText { text: "/"; color: theme.subtleText; font.family: Style.font.family; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
          }
          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.service) root.service.togglePalette() }
        }
      }
    }

    // Right compact action icons: [👁 S] [▣ H] [↻ R] [⚙]
    Row {
      spacing: Style.space(3)

      // Anti-spoiler toggle (S)
      Rectangle {
        id: spoilBtn
        readonly property bool on: !!(root.service && root.service.antiSpoiler)
        width: Style.space(26); height: Style.space(26); radius: theme.subtleRadius(6)
        color: spoilBtn.on ? Util.alpha(theme.warningColor, 0.22) : (spoilMa.containsMouse ? theme.elevatedColor : "transparent")
        border.width: spoilBtn.on ? 1 : 0; border.color: Util.alpha(theme.warningColor, 0.6)
        VectorIcon { anchors.centerIn: parent; name: spoilBtn.on ? "eyeOff" : "eye"; iconSize: Style.space(13); color: spoilBtn.on ? theme.warningColor : theme.mutedText }
        MouseArea { id: spoilMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.service) root.service.toggleSpoiler() }
      }

      // Matchday HUD toggle (H)
      Rectangle {
        id: hudBtn
        readonly property bool on: !!(root.service && root.service.hudVisible)
        width: Style.space(26); height: Style.space(26); radius: theme.subtleRadius(6)
        color: hudBtn.on ? Util.alpha(Commons.Color.accent, 0.22) : (hudMa.containsMouse ? theme.elevatedColor : "transparent")
        border.width: hudBtn.on ? 1 : 0; border.color: Util.alpha(Commons.Color.accent, 0.6)
        VectorIcon { anchors.centerIn: parent; name: "hud"; iconSize: Style.space(13); color: hudBtn.on ? Commons.Color.accent : theme.mutedText }
        MouseArea { id: hudMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.service) root.service.toggleHud() }
      }

      // Refresh (R)
      Rectangle {
        width: Style.space(26); height: Style.space(26); radius: theme.subtleRadius(6)
        color: refMa.containsMouse ? theme.elevatedColor : "transparent"
        VectorIcon {
          anchors.centerIn: parent; name: "refresh"; iconSize: Style.space(13)
          color: (root.service && root.service.loading) ? Commons.Color.accent : theme.mutedText
          RotationAnimation on rotation {
            from: 0; to: 360; duration: 900; loops: Animation.Infinite
            running: !!(root.service && root.service.loading && !theme.reduceMotion)
          }
        }
        MouseArea { id: refMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.service) root.service.refresh() }
      }

      // Settings toggle
      Rectangle {
        width: Style.space(26); height: Style.space(26); radius: theme.subtleRadius(6)
        color: root.isSettings ? Util.alpha(Commons.Color.accent, 0.22) : (setMa.containsMouse ? theme.elevatedColor : "transparent")
        border.width: root.isSettings ? 1 : 0; border.color: Util.alpha(Commons.Color.accent, 0.6)
        VectorIcon { anchors.centerIn: parent; name: "settings"; iconSize: Style.space(13); color: root.isSettings ? Commons.Color.accent : theme.mutedText }
        MouseArea { id: setMa; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: if (root.service) root.service.showingSettings = !root.service.showingSettings }
      }
    }
  }

  // Bottom hairline under header
  Rectangle {
    Layout.fillWidth: true
    Layout.preferredHeight: 1
    color: theme.hairlineColor
  }
}
