import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

BarIndicator {
  id: root

  property bool recording: false
  // Optional contract with the indicators card: unknown until the first --status
  // answered; busy from pressing Stop until the recording is gone.
  property bool known: false
  property bool stopPending: false
  readonly property bool busy: stopPending

  active: recording
  activeText: "󰻂"
  inactiveText: "󰻂"
  activeTooltipText: I18n.t("bar.stopRecording")
  inactiveTooltipText: I18n.t("bar.screenRecording")

  function refresh() {
    if (!root.bar || statusProc.running) return
    statusProc.command = ["omarchy-capture-screenrecording", "--status"]
    statusProc.running = true
  }

  onBarChanged: refresh()
  Component.onCompleted: refresh()

  Connections {
    target: root.indicatorHost
    ignoreUnknownSignals: true
    function onRefreshRequested() { root.refresh() }
  }

  Process {
    id: statusProc
    onExited: function(exitCode) {
      root.recording = exitCode === 0
      root.known = true
    }
  }

  onRecordingChanged: if (!recording) stopPending = false

  // Pressing the row while recording stops it; the card shows it as working until
  // the status says so (the timer is the way out if the status never changes).
  Connections {
    target: root
    function onPressed() {
      if (!root.recording) return
      root.stopPending = true
      stopGuard.restart()
    }
  }

  Timer {
    id: stopGuard
    interval: 6000
    onTriggered: {
      root.stopPending = false
      root.refresh()
    }
  }

  onPressed: function() {
    if (root.bar) {
      root.bar.run(root.recording ? "omarchy-capture-screenrecording --stop-recording" : "omarchy-menu toggle trigger.capture.screenrecord")
    }
  }
}
