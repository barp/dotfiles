import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Ui

// Centred fcitx5 candidate panel.
//
// classicui draws candidates at the cursor rectangle the client reports.
// Proton games report none, so Wine falls back to the bottom-left corner of
// the window and fcitx draws there. There is no setting for this -- it is an
// open fcitx5 feature request. kimpanel is the way out: fcitx hands the
// candidate data to an external panel and that panel chooses placement. This
// one ignores placement entirely and pins the list to the middle of the
// screen.
//
// Overlay layer, so it sits above a fullscreen game; empty input region, so it
// never swallows a click meant for the game underneath.
Item {
  id: root

  // 0 is dead centre. Negative lifts, positive drops.
  readonly property int verticalOffset: 0
  readonly property int candidateSize: Style.font.display
  readonly property int labelSize: Style.font.title

  readonly property int pad: Style.space(14)
  readonly property int rowGap: Style.space(4)
  readonly property int labelGap: Style.space(10)
  readonly property int rowPadH: Style.space(10)
  readonly property int rowPadV: Style.space(4)

  property string preedit: ""
  property bool preeditVisible: false
  property string aux: ""
  property bool auxVisible: false
  property var labels: []
  property var texts: []
  property int cursor: -1
  property bool hasPrev: false
  property bool hasNext: false
  property bool tableVisible: false

  readonly property bool hasCandidates: root.tableVisible && root.texts.length > 0
  readonly property bool hasPreedit: root.preeditVisible && root.preedit.length > 0
  // Aux carries two different things: the position readout during conversion
  // ("[2/19]"), and the input-method indicator fcitx shows on Ctrl+Space
  // ("あ (Hiragana)"). The latter arrives with no candidates and no preedit,
  // so aux has to be able to put the panel on screen by itself -- otherwise
  // switching input method shows nothing at all.
  readonly property bool hasAux: root.auxVisible && root.aux.length > 0
  readonly property bool shown: root.hasCandidates || root.hasPreedit || root.hasAux

  readonly property string bridgePath:
    Qt.resolvedUrl("kimpanel-bridge.py").toString().replace("file://", "")

  function apply(line) {
    var s
    try {
      s = JSON.parse(line)
    } catch (e) {
      return // the bridge's stderr diagnostics are not state
    }
    root.preedit = s.preedit || ""
    root.preeditVisible = !!s.preeditVisible
    root.aux = s.aux || ""
    root.auxVisible = !!s.auxVisible
    root.labels = s.labels || []
    root.texts = s.texts || []
    root.cursor = s.cursor === undefined ? -1 : s.cursor
    root.hasPrev = !!s.hasPrev
    root.hasNext = !!s.hasNext
    root.tableVisible = !!s.tableVisible
  }

  Process {
    id: bridge
    command: ["/usr/bin/python3", root.bridgePath]
    running: true
    stdout: SplitParser {
      onRead: function (line) { root.apply(line) }
    }
    // If the bridge dies fcitx loses the bus name and classicui takes back
    // over -- degraded, never broken. Pause before retrying so a startup
    // error cannot hot-loop.
    onExited: function (code, status) {
      console.log("ime-panel: bridge exited code=" + code + " status=" + status)
      restartTimer.restart()
    }
  }

  Timer {
    id: restartTimer
    interval: 3000
    repeat: false
    onTriggered: if (!bridge.running) bridge.running = true
  }

  PanelWindow {
    id: panel
    visible: root.shown
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-ime-panel"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    // Display-only: an empty input region keeps clicks going through.
    mask: Region {}

    BorderSurface {
      id: card
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.verticalCenter: parent.verticalCenter
      anchors.verticalCenterOffset: root.verticalOffset
      width: card.borderLeft + root.pad + content.implicitWidth + root.pad + card.borderRight
      height: card.borderTop + root.pad + content.implicitHeight + root.pad + card.borderBottom
      color: Util.alpha(Color.popups.background, 0.97)
      borderSpec: Border.surfaceSpec("popups", "border", Color.popups.border,
                                     Math.max(1, Style.space(2)))
      radius: Style.cornerRadius

      Column {
        id: content
        anchors.fill: parent
        anchors.topMargin: card.borderTop + root.pad
        anchors.rightMargin: card.borderRight + root.pad
        anchors.bottomMargin: card.borderBottom + root.pad
        anchors.leftMargin: card.borderLeft + root.pad
        spacing: root.rowGap

        Text {
          visible: root.hasPreedit
          text: root.preedit
          color: Color.popups.text
          font.family: Style.font.family
          font.pixelSize: root.candidateSize
        }

        Repeater {
          model: root.texts.length

          // A filled pill rather than coloured text: which candidate is
          // selected has to read at a glance over a moving game.
          Rectangle {
            id: rowPill
            readonly property bool selected: index === root.cursor
            implicitWidth: cells.implicitWidth + root.rowPadH * 2
            implicitHeight: cells.implicitHeight + root.rowPadV * 2
            radius: Math.max(2, Style.space(4))
            color: selected ? Color.menu.selectedBackground : "transparent"

            Row {
              id: cells
              anchors.centerIn: parent
              spacing: root.labelGap

              Text {
                anchors.verticalCenter: parent.verticalCenter
                text: index < root.labels.length && root.labels[index].length > 0
                  ? root.labels[index]
                  : (index + 1) + ". "
                color: rowPill.selected ? Color.menu.selectedText : Color.muted
                font.family: Style.font.family
                font.pixelSize: root.labelSize
              }

              Text {
                text: root.texts[index]
                color: rowPill.selected ? Color.menu.selectedText : Color.popups.text
                font.family: Style.font.family
                font.pixelSize: root.candidateSize
                font.bold: rowPill.selected
              }
            }
          }
        }

        // mozc reports position-in-set here, e.g. "[2/19]" -- the only hint
        // that the page on screen is a window onto a longer list.
        Text {
          visible: root.hasAux || (root.hasCandidates && (root.hasNext || root.hasPrev))
          text: {
            var parts = []
            if (root.aux.length > 0) parts.push(root.aux)
            if (root.hasPrev) parts.push("▴")
            if (root.hasNext) parts.push("▾")
            return parts.join("  ")
          }
          color: root.hasCandidates ? Color.muted : Color.popups.text
          font.family: Style.font.family
          font.pixelSize: root.hasCandidates ? root.labelSize : root.candidateSize
        }
      }
    }
  }
}
