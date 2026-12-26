import QtQuick
import qs.Commons
import qs.Commons as Commons
import "../stores/Formatters.js" as Fmt
import ".."

// One sport button in the panel's top bar.
Rectangle {
  id: root

  property var service: null
  property string sport: "football"
  property bool selected: false
  property bool showLabel: true

  readonly property int liveN: root.service ? root.service.liveCountForSport(root.sport) : 0

  Theme { id: theme; userReduceMotion: !!(root.service && root.service.reduceMotion) }

  implicitHeight: Style.space(26)
  implicitWidth: pillRow.implicitWidth + Style.space(10)
  radius: theme.subtleRadius(6)
  color: root.selected ? Util.alpha(Commons.Color.accent, 0.20) : (pillMouse.containsMouse ? theme.elevatedColor : "transparent")
  border.width: root.selected ? 1 : 0
  border.color: Util.alpha(Commons.Color.accent, 0.55)

  Row {
    id: pillRow
    anchors.centerIn: parent
    spacing: Style.space(4)

    VectorIcon {
      name: root.sport
      iconSize: Style.space(12)
      color: root.selected ? Commons.Color.accent : theme.mutedText
      anchors.verticalCenter: parent.verticalCenter
    }
    PlainText {
      visible: root.showLabel || root.selected
      text: Fmt.sportShortLabel(root.sport)
      color: root.selected ? Commons.Color.accent : Commons.Color.foreground
      font.family: Style.font.family; font.pixelSize: Style.font.caption; font.bold: root.selected
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  // A game is live in this sport
  Rectangle {
    visible: root.liveN > 0
    anchors.top: parent.top; anchors.right: parent.right; anchors.margins: Style.space(2)
    width: Style.space(5); height: Style.space(5); radius: width / 2
    color: theme.liveColor
  }

  MouseArea {
    id: pillMouse
    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
    onClicked: if (root.service) root.service.switchSport(root.sport)
  }
}
