import QtQuick
import Quickshell.Io
import qs.Ui

// Push-to-talk dictation. Not one of the stock Omarchy indicator files (the
// orbital.floating-bar plugin carried an older copy that polled
// `omarchy-voxtype-status`, a script current Omarchy no longer ships). This one
// follows `voxtype status` directly and toggles through `omarchy-dictation`,
// which picks whichever dictation backend is configured.
BarIndicator {
  id: root

  // "stopped" (daemon not running), "idle", "recording" or "transcribing".
  property string dictationState: "stopped"

  // Optional contract with the indicators card.
  //   known      false until voxtype has answered once (or failed to start), so the
  //              card shows "Checking…" and not a made-up "stopped";
  //   available  false while the voice service is not running (the card explains it
  //              and offers the command that fixes it);
  //   busy       true while speech is being turned into text;
  //   lastError  why the last toggle failed, in one line ("" when it did not).
  property bool known: false
  readonly property bool available: dictationState !== "stopped"
  readonly property bool busy: dictationState === "transcribing"
  property string lastError: ""

  // Shown as the state line in the indicators popup while dictation is busy.
  readonly property string statusDetail: dictationState === "recording" ? "Recording"
    : dictationState === "transcribing" ? "Transcribing" : ""

  active: dictationState === "recording" || dictationState === "transcribing"
  activeText: dictationState === "transcribing" ? "󰔟" : "󰍬"
  inactiveText: "󰍬"
  activeTooltipText: statusDetail
  inactiveTooltipText: dictationState === "stopped" ? "Dictation (voice daemon not running)" : "Dictate"
  useActiveColor: dictationState === "recording"

  function update(raw) {
    var data = extractData(raw)
    root.dictationState = String(data.alt || data["class"] || "stopped")
    root.known = true
  }

  function startFollowing() {
    if (!statusProcess.running) statusProcess.running = true
    knownGuard.restart()
  }

  // A missing `voxtype` may never answer or exit; after this long it is simply stopped.
  Timer {
    id: knownGuard
    interval: 1500
    onTriggered: root.known = true
  }

  Component.onCompleted: startFollowing()

  Connections {
    target: root.indicatorHost
    ignoreUnknownSignals: true
    function onRefreshRequested() { root.startFollowing() }
  }

  // One long-lived process printing a JSON line on every change.
  Process {
    id: statusProcess
    command: ["voxtype", "status", "--follow", "--format", "json"]
    stdout: SplitParser {
      onRead: function(line) { root.update(line) }
    }
    onExited: function(exitCode) {
      root.dictationState = "stopped"
      root.known = true
      if (exitCode !== 0) console.warn("Dictation status stopped, exit code", exitCode)
    }
  }

  Process {
    id: toggleProcess
    command: ["omarchy-dictation", "toggle"]
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (text.trim() === "") return
        console.warn("Dictation toggle failed:", text.trim())
        root.lastError = root.failureMessage(text)
      }
    }
    onExited: function(exitCode) {
      if (exitCode !== 0 && root.lastError === "") root.lastError = root.failureMessage("")
    }
  }

  // "Couldn’t switch dictation." plus the first line of what the command printed.
  function failureMessage(detail) {
    var line = String(detail || "").split("\n")[0].trim()
    if (line.length > 80) line = line.slice(0, 79) + "…"
    return line === "" ? "Couldn’t switch dictation." : "Couldn’t switch dictation. " + line
  }

  onPressed: function() {
    if (toggleProcess.running) return
    root.lastError = ""
    toggleProcess.running = true
  }
}
