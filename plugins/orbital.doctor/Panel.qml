import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "DoctorModel.js" as Model
import "I18n.js" as I18n
import "../orbital.ui" as OrbitalUi

// Panel.qml — Diagnostics flyout popup for omarchy-doctor in the Orbital theme.
// Built on KeyboardPanel (Quattro / Quickshell), strictly adhering to Orbital tokens,
// zero emojis, safe terminal-only execution, and keyboard accessibility.
Panel {
  id: root
  moduleName: "orbital.doctor"
  ipcTarget: "orbital.doctor"
  manageIpc: false
  Component.onCompleted: Model.setI18n(I18n)

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property var doctorState: hostWidget ? hostWidget.doctorState : ({})
  readonly property string status: hostWidget ? hostWidget.status : "stopped"

  // Per-section state derived from state.json (pure function in DoctorModel.js)
  readonly property var sectionInfo: Model.sectionStates(root.doctorState, root.panelNow)

  // Manual expand/collapse overrides: -1 = follow the derived default, 0 = collapsed, 1 = expanded.
  // Kept apart from the derived state so state.json refreshes never reset the user's toggle.
  property int resourcesUser: -1
  property int actionsUser: -1
  property int integrityUser: -1
  property bool usageOpen: false
  property string usageExpandedKey: ""

  // Every time the panel opens, sections start from their derived default again
  onOpenedChanged: {
    if (root.opened) {
      root.resourcesUser = -1
      root.actionsUser = -1
      root.integrityUser = -1
    } else {
      root.usageOpen = false
      root.usageExpandedKey = ""
      if (compressedProc.running) compressedProc.running = false
      root.compressedZram = null
      root.compressedState = "measuring"
    }
  }

  // Palette and scales (spec sections 1-3). warning/success read the Orbital tokens when
  // they exist, otherwise the single interim fallback in Model.palette() (decision D1).
  readonly property var palette: Model.palette(tokens)
  readonly property color textSecondary: palette.textSecondary
  readonly property color warning: palette.warning
  readonly property color success: palette.success
  readonly property int sp1: Style.space(4)
  readonly property int sp2: Style.space(8)
  readonly property int sp3: Style.space(12)
  readonly property int sp4: Style.space(16)
  // Type floors: Style.font.* alone would go below the legibility minimum at small shell bases
  readonly property int fsTitle: Math.max(14, Style.font.title || 0)
  readonly property int fsBody: Math.max(12, Style.font.body || 0)
  readonly property int fsLabel: Math.max(11, Style.font.bodySmall || 0)
  // Section divider: white at 0.28 is >= 2.4:1 against the card on both backdrops (the default
  // tokens.outline, 0.18, is only 1.65:1 and read as missing). Neutral borders keep tokens.outline.
  readonly property color divider: tokens.alpha(tokens.text, 0.28)

  // Severity glyphs (section, pill, tile): never below 14px
  readonly property int iconSize: Math.max(14, root.fsLabel + 1)

  // Colour of a severity or display tier ("critical" | "warning" | "maintenance"/"info" | "ok")
  function severityColor(sev) {
    if (sev === "critical") return tokens.dangerBase
    if (sev === "warning") return root.warning
    if (sev === "info" || sev === "maintenance") return root.textSecondary
    return root.success
  }

  // Text-safe colour (critical text must use dangerText, spec section 3)
  function severityTextColor(sev) {
    return sev === "critical" ? tokens.dangerText : root.severityColor(sev)
  }

  // Distinct glyph per tier so colour is never the only cue (spec section 4)
  function severityGlyph(sev) {
    if (sev === "critical") return "dialog-error-symbolic"
    if (sev === "warning") return "dialog-warning-symbolic"
    if (sev === "info" || sev === "maintenance") return "dialog-information-symbolic"
    return "emblem-default-symbolic"
  }

  // Themed icon. Names the plugin ships under icons/ (white strokes) resolve from there:
  // the system symbolic set has a dark grey fill that OrbitalIcon's colourisation keeps
  // dark, which made the severity and footer glyphs nearly invisible.
  component DoctorIcon: OrbitalUi.OrbitalIcon {
    source: Model.LOCAL_ICONS.indexOf(name) !== -1 ? Qt.resolvedUrl("icons/" + name + ".svg") : ""
  }

  // Collapsible section: clickable header (chevron + severity glyph + title + summary when collapsed)
  // and an animated-height body. Content goes in as the default property.
  component SectionBox: Column {
    id: sec
    property string title: ""
    property string severity: "ok"
    property string summary: ""
    property string fontFamily: ""
    property color dotColor: root.success
    property color summaryColor: root.textSecondary
    property bool expanded: false
    // Summary needs its own line when it cannot sit beside the title at full size
    readonly property bool twoLine: !expanded && summary !== ""
      && summaryProbe.implicitWidth + secTitle.implicitWidth + root.sp2 > secText.width
    signal toggled()
    default property alias body: bodyHolder.data
    spacing: 0

    // Invisible probe: measures the summary at its single-line font size
    Text {
      id: summaryProbe
      visible: false
      text: sec.summary
      font.family: sec.fontFamily
      font.pixelSize: root.fsBody
    }

    Rectangle {
      id: secHeader
      width: sec.width
      height: sec.twoLine ? Style.space(28) + root.fsBody + root.sp1 : Style.space(28)
      radius: Style.space(6)
      color: secMouse.containsMouse ? tokens.alpha(tokens.text, 0.05) : "transparent"
      border.color: secHeader.activeFocus ? tokens.accent : "transparent"
      border.width: secHeader.activeFocus ? 2 : 0
      activeFocusOnTab: true

      Keys.onReturnPressed: sec.toggled()
      Keys.onEnterPressed: sec.toggled()
      Keys.onSpacePressed: sec.toggled()

      MouseArea {
        id: secMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: sec.toggled()
      }

      Row {
        anchors.fill: parent
        anchors.leftMargin: root.sp1
        anchors.rightMargin: root.sp1
        spacing: root.sp2

        Text {
          id: chevron
          text: "›"
          color: root.textSecondary
          font.family: sec.fontFamily
          font.pixelSize: Math.max(16, root.fsBody + 4)
          font.bold: true
          width: Style.space(10)
          horizontalAlignment: Text.AlignHCenter
          anchors.verticalCenter: parent.verticalCenter
          rotation: sec.expanded ? 90 : 0
          Behavior on rotation { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        }

        DoctorIcon {
          id: secGlyph
          size: root.iconSize
          name: root.severityGlyph(sec.severity === "ok" ? "ok" : sec.severity)
          tint: sec.dotColor
          anchors.verticalCenter: parent.verticalCenter
        }

        Item {
          id: secText
          width: parent.width - chevron.width - secGlyph.width - parent.spacing * 2
          height: parent.height
          anchors.verticalCenter: parent.verticalCenter

          Text {
            id: secTitle
            text: sec.title
            color: root.textSecondary
            font.family: sec.fontFamily
            font.pixelSize: root.fsLabel
            font.bold: true
            font.letterSpacing: root.fsLabel * 0.06
            wrapMode: Text.WordWrap
            width: Math.min(implicitWidth, secText.width)
            y: sec.twoLine ? root.sp1 : Math.round((parent.height - height) / 2)
          }

          // Collapsed summary. Single line, right aligned, when it fits beside the title;
          // otherwise it wraps to a second line under the title. Never elided.
          Text {
            id: secSummary
            visible: !sec.expanded && sec.summary !== ""
            text: sec.summary
            color: sec.summaryColor
            font.family: sec.fontFamily
            font.pixelSize: root.fsBody
            wrapMode: Text.WordWrap
            horizontalAlignment: sec.twoLine ? Text.AlignLeft : Text.AlignRight
            width: sec.twoLine ? secText.width : Math.max(0, secText.width - secTitle.width - root.sp2)
            anchors.right: parent.right
            y: sec.twoLine ? secTitle.y + secTitle.height + root.sp1 / 2 : Math.round((parent.height - height) / 2)
          }
        }
      }
    }

    Item {
      id: bodyHolder
      width: sec.width
      clip: true
      height: sec.expanded ? childrenRect.height + Style.space(6) : 0
      opacity: sec.expanded ? 1 : 0
      visible: height > 0
      Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
      Behavior on opacity { NumberAnimation { duration: 140 } }
    }
  }

  // 1px section divider; the container's spacing (sp3) gives equal air above and below.
  component Divider: Rectangle {
    height: 1
    color: root.divider
  }

  // Usage bar: neutral below warning, amber at warning, red at critical, with 1px limit ticks.
  // The value is always printed next to it, so the track is decoration, not information.
  component UsageBar: Item {
    id: bar
    property real percent: 0
    property real warn: 0
    property real crit: 0
    readonly property string tier: Model.barTier(percent, warn, crit)
    height: Style.space(6)

    Rectangle {
      anchors.fill: parent
      radius: height / 2
      color: tokens.alpha(tokens.text, 0.14)
    }

    Rectangle {
      height: parent.height
      radius: height / 2
      width: Math.min(parent.width, Math.max(0, parent.width * (bar.percent / 100.0)))
      color: Model.tierColor(bar.tier, root.palette, false)
    }

    Rectangle {
      visible: bar.warn > 0 && bar.warn < 100
      width: 1
      height: parent.height
      x: Math.round(parent.width * bar.warn / 100.0)
      color: tokens.alpha(tokens.text, 0.55)
    }

    Rectangle {
      visible: bar.crit > 0 && bar.crit < 100
      width: 1
      height: parent.height
      x: Math.round(parent.width * bar.crit / 100.0)
      color: tokens.alpha(tokens.text, 0.55)
    }
  }

  // Hover tooltip: explains a label in one sentence (technical names live here, never in labels).
  // Drop it inside any item; it fills the parent and shows above it after a short hover.
  component HoverTip: MouseArea {
    id: ht
    property string tip: ""
    property real tipX: 0
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
    onEntered: {
      var w = Math.min(htProbe.implicitWidth + root.sp3, Style.space(260))
      var left = ht.mapToItem(root, 0, 0).x
      ht.tipX = Math.min(0, root.width - root.sp2 - (left + w))
    }

    Timer {
      id: htTimer
      interval: 500
      running: ht.containsMouse && ht.tip !== ""
    }

    // Unwrapped probe: caps the tooltip width without a binding loop
    Text {
      id: htProbe
      visible: false
      text: ht.tip
      font.family: tokens.fontFamily
      font.pixelSize: root.fsBody
    }

    Rectangle {
      visible: ht.tip !== "" && ht.containsMouse && !htTimer.running
      z: 20
      x: ht.tipX
      y: -height - root.sp1
      width: Math.min(htProbe.implicitWidth + root.sp3, Style.space(260))
      height: htText.implicitHeight + root.sp2
      radius: Style.space(6)
      color: tokens.surface
      border.color: tokens.outline
      border.width: 1

      Text {
        id: htText
        anchors.centerIn: parent
        width: parent.width - root.sp3
        text: ht.tip
        wrapMode: Text.WordWrap
        color: tokens.text
        font.family: tokens.fontFamily
        font.pixelSize: root.fsBody
      }
    }
  }

  // PSI tile: tier border + value colour, plus a corner glyph so it reads without colour.
  // The glyph sits in the top-right corner, outside the text area: the label wraps in the
  // width left of it (never elided, never overlapped) and every tile in a row shares one height.
  component PsiTile: Rectangle {
    id: tile
    property string label: ""
    property string tip: ""
    property real value: 0
    property real warn: 0
    property real crit: 0
    property real rowHeight: 0
    readonly property string tier: Model.barTier(value, warn, crit)
    readonly property bool hasGlyph: tier !== "ok"
    readonly property real contentHeight: tileColumn.implicitHeight + root.sp2 * 2
    height: Math.max(contentHeight, rowHeight)
    radius: Style.space(6)
    color: tier === "critical" ? tokens.alpha(tokens.dangerBase, 0.10) : tokens.alpha(tokens.text, 0.05)
    border.width: 1
    border.color: tier === "ok" ? tokens.outline : tokens.alpha(Model.tierColor(tier, root.palette, false), 0.6)

    HoverTip { tip: tile.tip }

    DoctorIcon {
      visible: tile.hasGlyph
      size: root.iconSize
      name: root.severityGlyph(tile.tier)
      tint: Model.tierColor(tile.tier, root.palette, false)
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: root.sp2
      anchors.rightMargin: root.sp1
    }

    Column {
      id: tileColumn
      x: root.sp2
      y: root.sp2
      width: parent.width - root.sp2 * 2
      spacing: root.sp1 / 2

      Text {
        // Room for the corner glyph only when it is shown
        width: parent.width - (tile.hasGlyph ? root.iconSize + root.sp1 - root.sp2 + root.sp1 : 0)
        text: tile.label
        color: root.textSecondary
        font.family: tokens.fontFamily
        font.pixelSize: root.fsLabel
        font.bold: true
        wrapMode: Text.Wrap
      }
      Text {
        width: parent.width
        text: Model.formatPercent(tile.value)
        color: tile.tier === "ok" ? tokens.text : Model.tierColor(tile.tier, root.palette, true)
        font.family: "JetBrainsMono Nerd Font, monospace"
        font.pixelSize: root.fsBody
        font.bold: true
      }
    }
  }

  // Footer button: tone from tokens (primary only when asked), 2px accent focus ring with 2px offset.
  component FooterButton: Rectangle {
    id: fb
    property bool primary: false
    property string iconName: ""
    property string label: ""
    property string tip: ""
    property int cursor: Qt.PointingHandCursor
    signal activated()
    readonly property var toneSpec: tokens.tone(primary ? "primary" : "neutral", fbMouse.containsMouse)
    height: Style.space(30)
    radius: tokens.controlRadius
    color: fbMouse.pressed ? tokens.alpha(tokens.text, 0.11) : toneSpec.fill
    border.color: toneSpec.border
    border.width: 1
    activeFocusOnTab: true

    Keys.onReturnPressed: fb.activated()
    Keys.onEnterPressed: fb.activated()
    Keys.onSpacePressed: fb.activated()

    Rectangle {
      visible: fb.activeFocus
      anchors.fill: parent
      anchors.margins: -4
      radius: fb.radius + 2
      color: "transparent"
      border.color: tokens.accent
      border.width: 2
    }

    MouseArea {
      id: fbMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: fb.cursor
      onClicked: fb.activated()
    }

    // Long wording lives in the tooltip (shown above the button after a short hover)
    Timer {
      id: tipTimer
      interval: 500
      running: fbMouse.containsMouse && fb.tip !== ""
    }

    Rectangle {
      visible: fb.tip !== "" && fbMouse.containsMouse && !tipTimer.running
      z: 10
      width: tipText.implicitWidth + root.sp3
      height: tipText.implicitHeight + root.sp2
      x: 0
      y: -height - root.sp1
      radius: Style.space(6)
      color: tokens.surface
      border.color: tokens.outline
      border.width: 1

      Text {
        id: tipText
        anchors.centerIn: parent
        text: fb.tip
        color: tokens.text
        font.family: tokens.fontFamily
        font.pixelSize: root.fsBody
      }
    }

    Row {
      anchors.centerIn: parent
      spacing: root.sp1 + 2
      width: Math.min(implicitWidth, parent.width - root.sp2)

      DoctorIcon {
        size: 14
        name: fb.iconName
        tint: tokens.text
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: fb.label
        color: tokens.text
        font.family: tokens.fontFamily
        font.pixelSize: root.fsBody
        font.bold: true
        elide: Text.ElideRight
        width: Math.min(implicitWidth, fb.width - root.sp2 - 14 - root.sp1 - 2)
        anchors.verticalCenter: parent.verticalCenter
      }
    }
  }

  // Local ticker for live relative timestamps inside the popup
  property double panelNow: Date.now()
  Timer {
    interval: 3000
    running: root.opened
    repeat: true
    onTriggered: root.panelNow = Date.now()
  }

  function open() {
    root.panelNow = Date.now()
    root.controller.show()
  }

  function close() {
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  // Safe terminal command execution (TTY required, zero direct UI cleanups)
  function runTerminalCommand(commandString) {
    var cmd = String(commandString === null || commandString === undefined ? "" : commandString).trim()
    if (!cmd) return
    root.close()
    if (root.bar && typeof root.bar.run === "function") {
      root.bar.run(Model.floatingTerminalCommand(cmd))
    } else {
      runnerProc.command = ["foot", "-e", "bash", "-c", cmd]
      runnerProc.running = false
      runnerProc.running = true
    }
  }

  // View actions (open something to look at, change nothing): the failed-services
  // inspector and the biggest-memory-users monitor. What each one runs is defined in
  // Model.VIEW_ACTIONS; the memory command can be overridden with ORBITAL_DOCTOR_MEMORY_CMD.
  function runViewAction(viewId) {
    var spec = Model.viewActionSpec(viewId)
    if (!spec) return
    if (spec.panel === "usage") {
      root.usageOpen = true
      return
    }
    if (spec.script) {
      root.runTerminalCommand(root.resolveDoctorScriptCmd(spec.script))
    } else {
      root.runTerminalCommand(Quickshell.env("ORBITAL_DOCTOR_MEMORY_CMD") || spec.command)
    }
  }

  readonly property string localPluginDir: {
    var u = String(Qt.resolvedUrl("."))
    return u.indexOf("file://") === 0 ? u.slice(7).replace(/\/+$/, "") : ""
  }

  // Dynamic resolution of doctor helper scripts across installed plugins, local plugin dir, PATH, and dev fallback
  function resolveDoctorScriptCmd(scriptName, args) {
    var extra = args ? " " + args : ""
    var localExec = root.localPluginDir
      ? 'elif [[ -x "' + root.localPluginDir + '/' + scriptName + '" ]]; then cmd="' + root.localPluginDir + '/' + scriptName + '"; '
      : ""
    var isPy = scriptName.slice(-3) === ".py"
    var pyFallback = isPy
      ? 'elif [[ -f "$p" ]]; then cmd="$p"; runner="python3"; '
        + (root.localPluginDir ? 'elif [[ -f "' + root.localPluginDir + '/' + scriptName + '" ]]; then cmd="' + root.localPluginDir + '/' + scriptName + '"; runner="python3"; ' : "")
      : ""
    return 'runner=""; p="$HOME/.config/omarchy/plugins/orbital.doctor/' + scriptName + '"; if [[ -x "$p" ]]; then cmd="$p"; ' + localExec + pyFallback + 'elif command -v ' + scriptName + ' >/dev/null 2>&1; then cmd="$(command -v ' + scriptName + ')"; elif [[ -x "/mnt/dados/projects/omarchy-orbital-theme/scripts/' + scriptName + '" ]]; then cmd="/mnt/dados/projects/omarchy-orbital-theme/scripts/' + scriptName + '"; else cmd="' + scriptName + '"; fi; if [[ -n "$runner" ]]; then exec "$runner" "$cmd"' + extra + '; else exec "$cmd"' + extra + '; fi'
  }

  // Direct AI agent diagnosis launch (exact orbital.crash pattern: Quickshell.execDetached without intermediary presentation terminal)
  function diagnoseWithAi() {
    root.close()
    Quickshell.execDetached(["bash", "-c", root.resolveDoctorScriptCmd("omarchy-agent-doctor.sh")])
  }

  Process {
    id: runnerProc
    command: []
  }

  property bool isSanitizing: false

  Process {
    id: sanitizerProc
    command: ["bash", "-c", root.resolveDoctorScriptCmd("sanitize-station.sh")]
    onStarted: {
      root.isSanitizing = true
    }
    onExited: function(exitCode, exitStatus) {
      root.isSanitizing = false
      if (root.hostWidget && typeof root.hostWidget.reload === "function") {
        root.hostWidget.reload()
      }
    }
  }

  // Single place to tune how far this panel floats from the screen edge and from the bar.
  // ONE edge inset for all four sides: screen edges, the distance to the bar and the cap on the
  // card height. It scales with the shell font base like every other Style.space() value and
  // deliberately ignores Style.gapsOut (the global Hyprland gap), which made the margins differ.
  readonly property int panelEdgeInset: Math.round(Style.space(16))

  // Finding actions (coredump Dismiss, Docker Clean, ...): same Process mechanism as the
  // sanitizer, but silent (JSON on stdout). One action at a time, identified by its action_id.
  property string actionRunningId: ""
  readonly property bool isActing: actionRunningId !== ""
  property string actionMessage: ""
  property bool actionOk: false
  property int actionExitCode: -1
  readonly property int actionTimeoutMs: 60000
  readonly property int actionStreamGraceMs: 800
  readonly property int actionResultMs: 8000
  // "+N more" expansion of the attention block (collapsed by default)
  property bool attentionExpanded: false

  function showActionResult(ok, message) {
    root.actionOk = ok
    root.actionMessage = message
    root.actionRunningId = ""
    actionTimeoutTimer.stop()
    actionGraceTimer.stop()
    actionResultTimer.restart()
  }

  // Finishes from the exit code plus whatever the collector holds right now.
  function finishAction() {
    if (!root.isActing) return
    var result = Model.parseActionResult(root.actionExitCode, actionCollector.text, root.actionRunningId)
    root.showActionResult(result.ok, result.message)
    if (result.ok && root.hostWidget && typeof root.hostWidget.reload === "function") {
      root.hostWidget.reload()
    }
  }

  Timer {
    id: actionGraceTimer
    interval: root.actionStreamGraceMs
    repeat: false
    onTriggered: root.finishAction()
  }

  Timer {
    id: actionTimeoutTimer
    interval: root.actionTimeoutMs
    repeat: false
    onTriggered: {
      if (!root.isActing) return
      actionProc.running = false
      root.showActionResult(false, I18n.t("Action timed out"))
    }
  }

  Timer {
    id: actionResultTimer
    interval: root.actionResultMs
    repeat: false
    onTriggered: root.actionMessage = ""
  }

  Process {
    id: actionProc
    command: Model.actionArgv(root.actionRunningId)
    stdout: StdioCollector {
      id: actionCollector
      // Exit already seen: stream is complete, finish right away.
      onStreamFinished: {
        if (root.isActing && root.actionExitCode !== -1) root.finishAction()
      }
    }
    onExited: function(exitCode, exitStatus) {
      if (!root.isActing) return
      root.actionExitCode = exitCode
      // Give the stream a short moment to flush, then finish with what we have.
      actionGraceTimer.restart()
    }
  }

  function runAction(actionId) {
    if (root.isActing || actionProc.running) return
    if (Model.actionArgv(actionId).length === 0) return
    root.actionMessage = ""
    root.actionExitCode = -1
    actionResultTimer.stop()
    actionTimeoutTimer.restart()
    root.actionRunningId = actionId
    actionProc.running = true
  }

  function startBackgroundSanitization() {
    if (root.isSanitizing) return
    root.isSanitizing = true
    sanitizerProc.running = false
    sanitizerProc.running = true
  }

  OrbitalUi.OrbitalTokens { id: tokens }

  function expandUsageGroup(key) {
    root.usageOpen = true
    root.usageExpandedKey = String(key || "")
  }

  function triggerUsageTerminate(targetId) {
    usageCtl.pressTerminateById(targetId)
  }

  function cancelUsageTerminate() {
    usageCtl.cancelTerminate("")
  }

  function copyText(text) {
    var value = String(text || "")
    if (!value) return
    Quickshell.execDetached(["wl-copy", "--", value])
  }

  function startTerminateDemo() {
    Quickshell.execDetached(["sleep", "60"])
    root.usageOpen = true
    root.usageExpandedKey = "sleep"
    demoRefreshTimer.restart()
  }

  Timer {
    id: demoRefreshTimer
    interval: 250
    repeat: false
    onTriggered: usageCtl.refreshNow()
  }

  // Compressed memory row data: the light "--zram" run of the usage collector (no process scan),
  // only while the Doctor is open. Runs never overlap and a run past the timeout is dropped.
  property var compressedZram: null
  property string compressedState: "measuring"
  readonly property var compressedView: Model.compressedMemoryView(compressedZram, compressedState)

  Process {
    id: compressedProc
    command: []
    stdout: StdioCollector { id: compressedCollector }
    onExited: function(exitCode, exitStatus) {
      compressedTimeout.stop()
      if (!root.opened) return
      var zram = exitCode === 0 ? Model.parseCompressedProbe(compressedCollector.text) : null
      if (zram) {
        root.compressedZram = zram
        root.compressedState = "ok"
      } else if (root.compressedZram === null) {
        root.compressedState = "failed"
      }
    }
  }

  Timer {
    id: compressedTimeout
    interval: Model.USAGE_TIMEOUT_MS
    onTriggered: if (compressedProc.running) compressedProc.running = false
  }

  Timer {
    id: compressedTick
    interval: Model.USAGE_REFRESH_MS
    running: root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (compressedProc.running) return
      compressedProc.command = ["bash", "-c", root.resolveDoctorScriptCmd("usage-snapshot.py", "--zram")]
      compressedTimeout.restart()
      compressedProc.running = true
    }
  }

  UsageController {
    id: usageCtl
    panelOpen: root.opened
    viewOpen: root.usageOpen
    orderFrozen: usageViewReplace.listInteracting || usageViewSide.listInteracting
    limits: Model.criticalLimits(root.doctorState)
    resolveCommand: function(args) { return root.resolveDoctorScriptCmd("usage-snapshot.py", args) }
    resolveTerminateCommand: function(args) { return root.resolveDoctorScriptCmd(Model.USAGE_TERMINATE_SCRIPT, args) }
  }

  readonly property var usagePlacement: Model.usagePlacement({
    screenW: panel.screenW,
    barPos: panel.barPos,
    barThickness: panel.barThickness,
    inset: root.panelEdgeInset,
    doctorX: panel.cardOrigin.x,
    doctorW: panel.contentWidth,
    usageW: Style.space(Model.USAGE_PANEL_WIDTH),
    gap: Style.space(Model.USAGE_SIDE_GAP),
    anchorScreenX: panel.anchorScreenPos.x
  })

  Item {
    id: usageSideAnchor
    parent: root.anchorItem
    x: root.usagePlacement.anchorLocalX
    y: 0
    width: 0
    height: root.anchorItem ? root.anchorItem.height : 0
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: false
    focusTarget: (root.usageOpen && root.usagePlacement.mode === "replace") ? usageViewReplace : keyCatcher

    // Placement: same contract as orbital.notifications / orbital.clock (the reference
    // panels use KeyboardPanel defaults). With the bar at the bottom the card's bottom edge is
    // pinned `panelEdgeInset` above the bar and it grows upward, so expanding or collapsing a
    // section never moves the anchored edge. `margin` (screen edges, sides and the far edge) and
    // `gap` (distance to the bar) are the same token. Height is capped at
    // screen - bar - 2 * panelEdgeInset (Model.cardMaxHeight), so the top margin equals the bottom
    // one, and the sections Flickable scrolls only when that cap is hit.
    margin: root.panelEdgeInset
    gap: root.panelEdgeInset

    contentWidth: (root.usageOpen && root.usagePlacement.mode === "replace")
      ? panel.fittedContentWidth(Style.space(Model.USAGE_PANEL_WIDTH))
      : panel.fittedContentWidth(Style.space(440))
    // The cap keeps the card `panelEdgeInset` (the same margin as the bar gap and the sides) away from
    // the far screen edge too; anything taller scrolls inside the sections Flickable.
    contentHeight: (root.usageOpen && root.usagePlacement.mode === "replace")
      ? panel.fittedContentHeight(
          usageViewReplace.naturalHeight,
          Model.cardMaxHeight(panel.screenH, panel.barThickness, root.panelEdgeInset))
      : panel.fittedContentHeight(
          topColumn.implicitHeight + sectionsColumn.implicitHeight + footerColumn.implicitHeight
          + root.sp3 * 2 + tokens.padding * 2,
          Model.cardMaxHeight(panel.screenH, panel.barThickness, root.panelEdgeInset))

    UsagePanel {
      id: usageViewReplace
      anchors.fill: parent
      visible: root.usageOpen && root.usagePlacement.mode === "replace"
      tokens: tokens
      tones: root.palette
      fsTitle: root.fsTitle
      fsBody: root.fsBody
      fsLabel: root.fsLabel
      sp1: root.sp1
      sp2: root.sp2
      sp3: root.sp3
      pad: tokens.padding
      viewState: usageCtl.viewState
      summary: usageCtl.summary
      programsByKey: usageCtl.programsByKey
      orderKeys: usageCtl.orderKeys
      maxima: usageCtl.maxima
      measuring: usageCtl.measuring
      sort: usageCtl.sort
      expandedKey: root.usageExpandedKey
      limits: usageCtl.limits
      capHeight: Model.cardMaxHeight(panel.screenH, panel.barThickness, root.panelEdgeInset)
      chromeHeight: panel.verticalContentInset
      footerText: Model.usageFooterText(usageCtl.viewState, usageCtl.ageMs, false)
      staleText: Model.usageStaleText(usageCtl.viewState, usageCtl.ageMs)
      errorInfo: usageCtl.errorInfo
      terminateState: usageCtl.terminateState
      hasConfirmTerminate: usageCtl.hasConfirmTerminate
      terminateInteracting: usageCtl.terminateInteracting
      onSortRequested: function(key) { usageCtl.setSortKey(key) }
      onToggleRequested: function(key) { root.usageExpandedKey = root.usageExpandedKey === key ? "" : key }
      onPauseToggled: function() { usageCtl.togglePause() }
      onBackRequested: function() { root.usageOpen = false }
      onRetryRequested: function() { usageCtl.retry() }
      onTerminalRequested: function() { root.runTerminalCommand(Quickshell.env("ORBITAL_DOCTOR_MEMORY_CMD") || Model.MEMORY_USERS_COMMAND) }
      onEscapePressed: function() { root.usageOpen = false }
      onTerminatePressed: function(targetId, targets, memoryBytes, estimated) { usageCtl.pressTerminate(targetId, targets, memoryBytes, estimated) }
      onStopServicePressed: function(targetId) { usageCtl.pressStopService(targetId) }
      onStartServicePressed: function(targetId) { usageCtl.pressStartService(targetId) }
      onCopyRequested: function(text) { root.copyText(text) }
      onTerminateCancelled: function(targetId) { usageCtl.cancelTerminate(targetId) }
      onTerminateDismissed: function(targetId) { usageCtl.dismissTerminate(targetId) }
    }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      visible: !(root.usageOpen && root.usagePlacement.mode === "replace")

      Keys.onEscapePressed: function(event) {
        if (usageCtl.hasConfirmTerminate) {
          usageCtl.cancelTerminate("")
          event.accepted = true
          return
        }
        root.close()
        event.accepted = true
      }

      // Inner top highlight (spec section 7). The outer drop shadow needs a hook on the card
      // surface, which KeyboardPanel owns (see delivery report).
      Rectangle {
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 1
        color: tokens.alpha(tokens.text, 0.08)
      }

      // Fixed top: header + attention block (always visible)
      Item {
        anchors.fill: parent
        anchors.margins: tokens.padding

        Column {
          id: topColumn
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          spacing: root.sp3

          // -------------------------------------------------------------
          // Header: title + status pill on row 1, subtitle on its own wrapping row
          // -------------------------------------------------------------
          Column {
            id: headerBlock
            width: parent.width
            spacing: root.sp1

            Row {
              id: headerRow
              width: parent.width
              height: Style.space(38)
              spacing: Style.space(10)

              DoctorIcon {
                id: headerIcon
                size: 24
                name: "emblem-system-symbolic"
                tint: tokens.accent
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: headerTitle
                text: "OMARCHY DOCTOR"
                color: tokens.text
                font.family: tokens.fontFamily
                font.pixelSize: root.fsTitle
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - headerIcon.width - statusPill.width - parent.spacing * 2
                wrapMode: Text.WordWrap
              }

              // Status Pill Tag: glyph + colour per tier
              Rectangle {
                id: statusPill
                anchors.verticalCenter: parent.verticalCenter
                height: Style.space(24)
                radius: Style.space(12)
                width: pillRow.implicitWidth + root.sp3 + root.sp1

                readonly property var badge: Model.badgeInfo(root.status)
                readonly property color badgeColor: Model.colorForStatus(root.status, root.palette)
                readonly property string glyphTier: root.status === "critical" ? "critical"
                  : (root.status === "warning" ? "warning"
                  : (root.status === "ok" ? "ok" : "info"))

                color: tokens.alpha(badgeColor, 0.16)
                border.color: tokens.alpha(badgeColor, 0.45)
                border.width: 1

                Row {
                  id: pillRow
                  anchors.centerIn: parent
                  spacing: root.sp1 + 2

                  DoctorIcon {
                    size: root.iconSize
                    name: root.severityGlyph(statusPill.glyphTier)
                    tint: statusPill.badgeColor
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: statusPill.badge.text
                    color: statusPill.badgeColor
                    font.family: tokens.fontFamily
                    font.pixelSize: root.fsLabel
                    font.bold: true
                    font.letterSpacing: root.fsLabel * 0.06
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }
              }
            }

            Text {
              width: parent.width
              text: {
                var updated = root.doctorState ? root.doctorState.updated_at : null
                var rel = Model.relativeTime(updated, root.panelNow)
                var daemon = (root.doctorState && root.doctorState.service && root.doctorState.service.active)
                  ? I18n.t("Monitoring is running")
                  : I18n.t("Monitoring is stopped")
                return I18n.t("Last check: %s · %s", [rel, daemon])
              }
              HoverTip {
                tip: (root.doctorState && root.doctorState.service && root.doctorState.service.active)
                  ? I18n.t("Background monitoring service is running (pid %s). Technical name: daemon.", [root.doctorState.service.pid])
                  : I18n.t("Background monitoring service is not running. Technical name: daemon.")
              }
              color: root.textSecondary
              font.family: tokens.fontFamily
              font.pixelSize: root.fsBody
              wrapMode: Text.WordWrap
            }
          }

          Divider { width: parent.width }

          // -------------------------------------------------------------
          // Attention: findings (warning/critical) of the doctor
          // -------------------------------------------------------------
          Column {
            id: attentionColumn
            width: parent.width
            spacing: root.sp2

            readonly property var attention: Model.attentionFindings(root.doctorState, 2)
            visible: attention.items.length > 0
            height: visible ? implicitHeight : 0

            // Heading row: ATTENTION label left, "+N more" / "Show fewer" right
            Item {
              width: parent.width
              height: Math.max(attentionLabel.implicitHeight, moreToggle.implicitHeight)

              Text {
                id: attentionLabel
                text: I18n.t("ATTENTION")
                color: root.textSecondary
                font.family: tokens.fontFamily
                font.pixelSize: root.fsLabel
                font.bold: true
                font.letterSpacing: root.fsLabel * 0.06
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: moreToggle
                visible: attentionColumn.attention.extra > 0
                text: root.attentionExpanded
                  ? I18n.t("Show fewer")
                  : I18n.t("+%d more", [attentionColumn.attention.extra])
                color: moreMouse.containsMouse ? tokens.text : root.textSecondary
                font.family: tokens.fontFamily
                font.pixelSize: root.fsLabel
                font.underline: true
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                activeFocusOnTab: true
                Keys.onReturnPressed: root.attentionExpanded = !root.attentionExpanded
                Keys.onSpacePressed: root.attentionExpanded = !root.attentionExpanded

                MouseArea {
                  id: moreMouse
                  anchors.fill: parent
                  anchors.margins: -root.sp1
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.attentionExpanded = !root.attentionExpanded
                }

                Rectangle {
                  anchors.fill: parent
                  anchors.margins: -2
                  z: -1
                  radius: Style.space(4)
                  color: "transparent"
                  border.color: moreToggle.activeFocus ? tokens.accent : "transparent"
                  border.width: moreToggle.activeFocus ? 2 : 0
                }
              }
            }

            Repeater {
              model: attentionColumn.attention.items.concat(root.attentionExpanded ? attentionColumn.attention.rest : [])

              // One row = 2-column grid: glyph | text column (title, culprit, hint, action)
              Rectangle {
                id: attentionItem
                required property var modelData
                width: attentionColumn.width
                height: itemGrid.implicitHeight + root.sp2 * 2
                radius: Style.space(6)
                readonly property bool isCritical: modelData.tier === "critical"
                readonly property string tier: modelData.tier || "warning"
                readonly property bool actionable: modelData.dismissible === true
                readonly property bool busy: root.actionRunningId === modelData.actionId
                property bool hintExpanded: false
                readonly property bool hintClamped: hintProbe.lineCount > 3

                color: isCritical ? tokens.alpha(tokens.dangerBase, 0.10) : tokens.alpha(tokens.text, 0.05)
                border.color: isCritical ? tokens.alpha(tokens.dangerBase, 0.35) : "transparent"
                border.width: isCritical ? 1 : 0

                // 3px critical stripe
                Rectangle {
                  visible: attentionItem.isCritical
                  width: 3
                  anchors.left: parent.left
                  anchors.top: parent.top
                  anchors.bottom: parent.bottom
                  radius: 1
                  color: tokens.dangerBase
                }

                // Unclamped probe: tells whether the hint needs "Show more"
                Text {
                  id: hintProbe
                  visible: false
                  width: textColumn.width
                  text: attentionItem.modelData.tip || ""
                  wrapMode: Text.WordWrap
                  font.family: tokens.fontFamily
                  font.pixelSize: root.fsBody
                }

                Row {
                  id: itemGrid
                  x: root.sp2 + (attentionItem.isCritical ? 3 : 0)
                  y: root.sp2
                  width: parent.width - root.sp2 * 2 - (attentionItem.isCritical ? 3 : 0)
                  spacing: root.sp2

                  DoctorIcon {
                    size: root.fsBody + 2
                    name: root.severityGlyph(attentionItem.tier)
                    tint: root.severityColor(attentionItem.tier)
                  }

                  Column {
                    id: textColumn
                    width: parent.width - root.fsBody - 2 - parent.spacing
                    spacing: root.sp1

                    // Title wraps (max 2 lines), never elided
                    Text {
                      width: parent.width
                      text: attentionItem.modelData.title
                      color: attentionItem.isCritical ? tokens.dangerText : tokens.text
                      font.family: tokens.fontFamily
                      font.pixelSize: root.fsBody
                      font.bold: true
                      wrapMode: Text.WordWrap
                      maximumLineCount: 2
                    }

                    // Main culprit (or coredump summary)
                    Text {
                      visible: text.length > 0
                      width: parent.width
                      text: attentionItem.modelData.summary || ""
                      color: root.textSecondary
                      font.family: tokens.fontFamily
                      font.pixelSize: root.fsBody
                      wrapMode: Text.WordWrap
                    }

                    // What to do: the full suggestion, clamped to 3 lines with "Show more"
                    Text {
                      visible: text.length > 0
                      width: parent.width
                      text: attentionItem.modelData.tip || ""
                      color: root.textSecondary
                      font.family: tokens.fontFamily
                      font.pixelSize: root.fsBody
                      wrapMode: Text.WordWrap
                      maximumLineCount: attentionItem.hintExpanded ? 1000 : 3
                      elide: attentionItem.hintExpanded ? Text.ElideNone : Text.ElideRight
                    }

                    Text {
                      id: hintToggle
                      visible: attentionItem.hintClamped
                      text: attentionItem.hintExpanded ? I18n.t("Show less") : I18n.t("Show more")
                      color: hintMouse.containsMouse ? tokens.text : root.textSecondary
                      font.family: tokens.fontFamily
                      font.pixelSize: root.fsLabel
                      font.underline: true
                      activeFocusOnTab: true
                      Keys.onReturnPressed: attentionItem.hintExpanded = !attentionItem.hintExpanded
                      Keys.onSpacePressed: attentionItem.hintExpanded = !attentionItem.hintExpanded

                      MouseArea {
                        id: hintMouse
                        anchors.fill: parent
                        anchors.margins: -root.sp1
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: attentionItem.hintExpanded = !attentionItem.hintExpanded
                      }

                      Rectangle {
                        anchors.fill: parent
                        anchors.margins: -2
                        z: -1
                        radius: Style.space(4)
                        color: "transparent"
                        border.color: hintToggle.activeFocus ? tokens.accent : "transparent"
                        border.width: hintToggle.activeFocus ? 2 : 0
                      }
                    }

                    // Action buttons on their own row under the hint: the fix the CLI can run and/or
                    // the view that opens the details. Both neutral (critical rows: danger fix).
                    Flow {
                      width: parent.width
                      spacing: root.sp2
                      visible: attentionItem.actionable || attentionItem.modelData.viewActionId !== ""

                      Rectangle {
                        id: btnAction
                        visible: attentionItem.actionable
                        readonly property var toneSpec: tokens.tone(attentionItem.isCritical ? "danger" : "neutral",
                          mouseAction.containsMouse && !root.isActing)
                        width: actionLabel.implicitWidth + root.sp3 * 2
                        height: Style.space(26)
                        radius: Style.space(6)
                        opacity: root.isActing ? 0.45 : 1.0
                        color: toneSpec.fill
                        border.color: toneSpec.border
                        border.width: 1
                        activeFocusOnTab: true

                        Keys.onReturnPressed: root.runAction(attentionItem.modelData.actionId)
                        Keys.onEnterPressed: root.runAction(attentionItem.modelData.actionId)
                        Keys.onSpacePressed: root.runAction(attentionItem.modelData.actionId)

                        // Focus ring: 2px accent outline, 2px offset
                        Rectangle {
                          visible: btnAction.activeFocus
                          anchors.fill: parent
                          anchors.margins: -4
                          radius: btnAction.radius + 2
                          color: "transparent"
                          border.color: tokens.accent
                          border.width: 2
                        }

                        MouseArea {
                          id: mouseAction
                          anchors.fill: parent
                          enabled: !root.isActing
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: root.runAction(attentionItem.modelData.actionId)
                        }

                        Text {
                          id: actionLabel
                          anchors.centerIn: parent
                          text: attentionItem.busy
                            ? (attentionItem.modelData.actionId === "coredumps" ? I18n.t("Dismissing...") : I18n.t("Cleaning..."))
                            : I18n.t(attentionItem.modelData.actionKey || "Clean")
                          color: btnAction.toneSpec.text
                          font.family: tokens.fontFamily
                          font.pixelSize: root.fsBody
                          font.bold: true
                        }
                      }

                      // View button: opens details in a terminal (neutral, never destructive)
                      Rectangle {
                        id: btnView
                        visible: attentionItem.modelData.viewActionId !== ""
                        readonly property var toneSpec: tokens.tone("neutral", mouseView.containsMouse)
                        width: viewLabel.implicitWidth + root.sp3 * 2
                        height: Style.space(26)
                        radius: Style.space(6)
                        color: mouseView.pressed ? tokens.alpha(tokens.text, 0.11) : toneSpec.fill
                        border.color: toneSpec.border
                        border.width: 1
                        activeFocusOnTab: true

                        Keys.onReturnPressed: root.runViewAction(attentionItem.modelData.viewActionId)
                        Keys.onEnterPressed: root.runViewAction(attentionItem.modelData.viewActionId)
                        Keys.onSpacePressed: root.runViewAction(attentionItem.modelData.viewActionId)

                        // Focus ring: 2px accent outline, 2px offset
                        Rectangle {
                          visible: btnView.activeFocus
                          anchors.fill: parent
                          anchors.margins: -4
                          radius: btnView.radius + 2
                          color: "transparent"
                          border.color: tokens.accent
                          border.width: 2
                        }

                        MouseArea {
                          id: mouseView
                          anchors.fill: parent
                          hoverEnabled: true
                          cursorShape: Qt.PointingHandCursor
                          onClicked: root.runViewAction(attentionItem.modelData.viewActionId)
                        }

                        Text {
                          id: viewLabel
                          anchors.centerIn: parent
                          text: I18n.t(attentionItem.modelData.viewActionKey)
                          color: btnView.toneSpec.text
                          font.family: tokens.fontFamily
                          font.pixelSize: root.fsBody
                          font.bold: true
                        }
                      }
                    }
                  }
                }
              }
            }

            // Result of the last action (success/failure); the item itself disappears on the next state refresh
            Text {
              visible: root.actionMessage.length > 0
              width: parent.width
              text: root.actionMessage
              color: root.actionOk ? root.success : tokens.dangerText
              font.family: tokens.fontFamily
              font.pixelSize: root.fsBody
              wrapMode: Text.WordWrap
            }

          }

          // Closes the attention block; same sp3 above and below as every other divider
          Divider {
            width: parent.width
            visible: attentionColumn.visible
          }
        }

        // Scrollable middle: collapsible sections (scroll is only a fallback)
        Flickable {
          id: flickable
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: topColumn.bottom
          anchors.topMargin: root.sp3
          anchors.bottom: footerColumn.top
          anchors.bottomMargin: root.sp3
          contentWidth: width
          contentHeight: sectionsColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          interactive: contentHeight > height

        Column {
          id: sectionsColumn
          width: flickable.width
          spacing: Style.space(8)

          // -------------------------------------------------------------
          // Resources (disk, RAM, zRAM) & PSI
          // -------------------------------------------------------------
          SectionBox {
            width: parent.width
            title: I18n.t("RESOURCES")
            severity: root.sectionInfo.resources.state
            fontFamily: tokens.fontFamily
            dotColor: root.severityColor(severity)
            summaryColor: severity === "ok" ? root.textSecondary : root.severityTextColor(severity)
            summary: root.sectionInfo.resources.summary
            expanded: root.resourcesUser >= 0 ? root.resourcesUser === 1 : root.sectionInfo.resources.defaultExpanded
            onToggled: root.resourcesUser = expanded ? 0 : 1

          Column {
            id: resourcesColumn
            width: parent.width
            spacing: root.sp2

            readonly property var limits: Model.criticalLimits(root.doctorState)

            // Disk Section (Clickable: Opens Full Storage Inspection)
            Rectangle {
              id: diskSectionBox
              width: parent.width
              height: diskColumn.implicitHeight + root.sp1 * 2
              radius: Style.space(6)
              color: mouseDisk.containsMouse ? tokens.alpha(tokens.text, 0.05) : "transparent"
              border.color: mouseDisk.containsMouse ? tokens.outline : "transparent"
              border.width: 1

              readonly property var diskData: (root.doctorState && root.doctorState.metrics && root.doctorState.metrics.disk)
                ? root.doctorState.metrics.disk : null
              readonly property real diskPct: diskData && typeof diskData.percent_used === "number" ? diskData.percent_used : 0
              readonly property string tier: Model.barTier(diskPct, resourcesColumn.limits.diskWarn, resourcesColumn.limits.diskCritical)

              MouseArea {
                id: mouseDisk
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.runTerminalCommand("omarchy-doctor scan --full")
              }

              Column {
                id: diskColumn
                x: root.sp1
                y: root.sp1
                width: parent.width - root.sp1 * 2
                spacing: root.sp1

                Item {
                  width: parent.width
                  height: Math.max(diskLabelRow.implicitHeight, diskValue.implicitHeight)

                  Row {
                    id: diskLabelRow
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: root.sp1

                    Text {
                      text: I18n.t("Main disk")
                      color: tokens.text
                      font.family: tokens.fontFamily
                      font.pixelSize: root.fsBody
                      font.bold: mouseDisk.containsMouse

                      HoverTip { tip: I18n.t("Click to open the full disk report.") }
                    }
                  }

                  Text {
                    id: diskValue
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: {
                      if (!diskSectionBox.diskData) return "N/D"
                      var used = Model.formatBytes(diskSectionBox.diskData.used_bytes)
                      var tot = Model.formatBytes(diskSectionBox.diskData.total_bytes)
                      var pct = Model.formatPercent(diskSectionBox.diskPct)
                      return used + " / " + tot + " (" + pct + ")"
                    }
                    color: diskSectionBox.tier === "ok" ? root.textSecondary : Model.tierColor(diskSectionBox.tier, root.palette, true)
                    font.family: "JetBrainsMono Nerd Font, monospace"
                    font.pixelSize: root.fsBody
                  }
                }

                UsageBar {
                  width: parent.width
                  percent: diskSectionBox.diskPct
                  warn: resourcesColumn.limits.diskWarn
                  crit: resourcesColumn.limits.diskCritical
                }
              }
            }

            // RAM and zRAM Section
            Column {
              id: ramColumn
              width: parent.width
              spacing: root.sp1

              readonly property var memData: (root.doctorState && root.doctorState.metrics && root.doctorState.metrics.memory)
                ? root.doctorState.metrics.memory : null
              readonly property real memPct: memData && typeof memData.percent_used === "number" ? memData.percent_used : 0
              readonly property string tier: Model.barTier(memPct, resourcesColumn.limits.memWarn, resourcesColumn.limits.memCrit)

              Item {
                width: parent.width
                height: Math.max(ramLabel.implicitHeight, ramValue.implicitHeight)

                Text {
                  id: ramLabel
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  text: I18n.t("Memory")
                  color: tokens.text
                  font.family: tokens.fontFamily
                  font.pixelSize: root.fsBody
                }
                Text {
                  id: ramValue
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: {
                    if (!ramColumn.memData) return "N/D"
                    var used = Model.formatBytes(ramColumn.memData.used || ramColumn.memData.used_bytes)
                    var tot = Model.formatBytes(ramColumn.memData.total || ramColumn.memData.total_bytes)
                    var pct = Model.formatPercent(ramColumn.memPct)
                    return used + " / " + tot + " (" + pct + ")"
                  }
                  color: ramColumn.tier === "ok" ? root.textSecondary : Model.tierColor(ramColumn.tier, root.palette, true)
                  font.family: "JetBrainsMono Nerd Font, monospace"
                  font.pixelSize: root.fsBody
                }
              }

              UsageBar {
                width: parent.width
                percent: ramColumn.memPct
                warn: resourcesColumn.limits.memWarn
                crit: resourcesColumn.limits.memCrit
              }

              // Compressed memory row: same label-left / value-right layout as Main disk and Memory.
              // The value is the RAM the squeezed programs really occupy, never a share of total RAM
              // (that would read as extra use); the note says it is already counted in Memory.
              Item {
                id: zramRow
                width: parent.width
                height: Math.max(zramLabel.implicitHeight, zramValue.implicitHeight)

                Text {
                  id: zramLabel
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  width: Math.max(0, zramRow.width - zramValue.implicitWidth - root.sp2)
                  text: root.compressedView.label
                  elide: Text.ElideRight
                  color: root.textSecondary
                  font.family: tokens.fontFamily
                  font.pixelSize: root.fsBody
                }

                Text {
                  id: zramValue
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  text: root.compressedView.value
                  wrapMode: Text.NoWrap
                  color: root.textSecondary
                  font.family: "JetBrainsMono Nerd Font, monospace"
                  font.pixelSize: root.fsBody
                }

                HoverTip { tip: root.compressedView.note }
              }

              Text {
                width: parent.width
                visible: root.compressedView.note !== ""
                text: root.compressedView.note
                wrapMode: Text.WordWrap
                color: root.textSecondary
                opacity: 0.8
                font.family: tokens.fontFamily
                font.pixelSize: root.fsLabel
              }
            }

            // PSI (Pressure Stall Information - 10s Kernel Avg)
            Column {
              id: psiColumn
              width: parent.width
              spacing: root.sp1

              readonly property var psiData: (root.doctorState && root.doctorState.metrics && root.doctorState.metrics.psi)
                ? root.doctorState.metrics.psi : null

              function avg10(key) {
                var d = psiData ? psiData[key] : null
                if (!d) return 0
                if (d.some && typeof d.some.avg10 === "number") return d.some.avg10
                if (typeof d.some_avg10 === "number") return d.some_avg10
                return 0
              }

              Text {
                width: parent.width
                text: I18n.t("How busy the system is")
                color: root.textSecondary
                font.family: tokens.fontFamily
                font.pixelSize: root.fsBody
                wrapMode: Text.WordWrap
              }

              Row {
                id: psiRow
                width: parent.width
                spacing: root.sp2
                readonly property real tileHeight: Math.max(psiIo.contentHeight, psiCpu.contentHeight, psiMem.contentHeight)

                PsiTile {
                  id: psiIo
                  rowHeight: psiRow.tileHeight
                  width: (parent.width - root.sp2 * 2) / 3
                  label: I18n.t("Disk waits")
                  tip: I18n.t("Share of the last 10 seconds that programs spent waiting for the disk. Technical name: I/O PSI.")
                  value: psiColumn.avg10("io")
                  warn: resourcesColumn.limits.ioPsiWarn
                  crit: resourcesColumn.limits.ioPsi
                }
                PsiTile {
                  id: psiCpu
                  rowHeight: psiRow.tileHeight
                  width: (parent.width - root.sp2 * 2) / 3
                  label: I18n.t("Processor waits")
                  tip: I18n.t("Share of the last 10 seconds that programs spent waiting for the processor. Technical name: CPU PSI.")
                  value: psiColumn.avg10("cpu")
                  warn: resourcesColumn.limits.cpuPsiWarn
                  crit: resourcesColumn.limits.cpuPsi
                }
                PsiTile {
                  id: psiMem
                  rowHeight: psiRow.tileHeight
                  width: (parent.width - root.sp2 * 2) / 3
                  label: I18n.t("Memory waits")
                  tip: I18n.t("Share of the last 10 seconds that programs spent waiting for memory. Technical name: RAM PSI.")
                  value: psiColumn.avg10("memory")
                  warn: resourcesColumn.limits.memPsiWarn
                  crit: resourcesColumn.limits.memPsi
                }
              }
            }

            // Always-available entry button to the usage panel
            Rectangle {
              id: btnOpenUsage
              width: parent.width
              height: Style.space(26)
              radius: Style.space(6)
              color: mouseUsage.containsMouse ? tokens.alpha(tokens.text, 0.08) : "transparent"
              border.color: tokens.outline
              border.width: 1

              MouseArea {
                id: mouseUsage
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.usageOpen = true
              }

              RowLayout {
                anchors.fill: parent
                anchors.leftMargin: root.sp2
                anchors.rightMargin: root.sp2
                spacing: root.sp1

                DoctorIcon {
                  size: 14
                  name: "usage-symbolic"
                  tint: tokens.text
                }

                Text {
                  Layout.fillWidth: true
                  text: I18n.t("See what is using memory and CPU")
                  color: tokens.text
                  font.family: tokens.fontFamily
                  font.pixelSize: root.fsLabel
                  elide: Text.ElideRight
                }

                DoctorIcon {
                  size: 12
                  name: "chevron-right-symbolic"
                  tint: root.textSecondary
                }
              }
            }
          }
          }

          // -------------------------------------------------------------
          // Bloco 3: Ações Automáticas Recentes (Self-Healing Log)
          // -------------------------------------------------------------
          SectionBox {
            width: parent.width
            title: I18n.t("RECENT AUTOMATIC ACTIONS")
            severity: root.sectionInfo.actions.state
            fontFamily: tokens.fontFamily
            dotColor: root.severityColor(severity)
            summaryColor: severity === "ok" ? root.textSecondary : root.severityTextColor(severity)
            summary: root.sectionInfo.actions.summary
            expanded: root.actionsUser >= 0 ? root.actionsUser === 1 : root.sectionInfo.actions.defaultExpanded
            onToggled: root.actionsUser = expanded ? 0 : 1

          Column {
            width: parent.width
            spacing: Style.space(8)

            readonly property var actions: (root.doctorState && Array.isArray(root.doctorState.recent_actions))
              ? root.doctorState.recent_actions : []

            // Empty state if no auto-actions were executed recently
            Rectangle {
              visible: parent.actions.length === 0
              width: parent.width
              height: Style.space(42)
              radius: Style.space(6)
              color: tokens.alpha(tokens.text, 0.03)
              border.color: tokens.outline

              Text {
                anchors.centerIn: parent
                width: parent.width - Style.space(20)
                text: I18n.t("No auto-cleanup needed. Resources within parameters.")
                color: root.textSecondary
                font.family: tokens.fontFamily
                font.pixelSize: root.fsBody
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
              }
            }

            // List of up to 3 recent actions
            Repeater {
              model: parent.actions.slice(0, 3)

              Rectangle {
                required property var modelData
                width: sectionsColumn.width
                height: Style.space(36)
                radius: Style.space(6)
                color: tokens.alpha(tokens.text, 0.05)

                Row {
                  anchors.fill: parent
                  anchors.margins: Style.space(8)
                  spacing: Style.space(8)

                  DoctorIcon {
                    size: 16
                    name: Model.recentActionIcon(modelData.action_type || modelData.action_id)
                    tint: root.textSecondary
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: modelData.description || modelData.message || I18n.t("Automatic maintenance")
                    color: tokens.text
                    font.family: tokens.fontFamily
                    font.pixelSize: root.fsBody
                    elide: Text.ElideRight
                    width: parent.width - 150
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: "+" + (modelData.freed_human || Model.formatBytes(modelData.freed_bytes))
                    color: root.success
                    font.family: "JetBrainsMono Nerd Font, monospace"
                    font.pixelSize: root.fsBody
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: "· " + Model.relativeTime(modelData.timestamp, root.panelNow)
                    color: root.textSecondary
                    font.family: tokens.fontFamily
                    font.pixelSize: root.fsBody
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }
              }
            }
          }
          }

          // -------------------------------------------------------------
          // Bloco 4: Integridade & Hardware (Systemd + SMART)
          // -------------------------------------------------------------
          SectionBox {
            width: parent.width
            title: I18n.t("HEALTH CHECKS")
            severity: root.sectionInfo.integrity.state
            fontFamily: tokens.fontFamily
            dotColor: root.severityColor(severity)
            summaryColor: severity === "ok" ? root.textSecondary : root.severityTextColor(severity)
            summary: root.sectionInfo.integrity.summary
            expanded: root.integrityUser >= 0 ? root.integrityUser === 1 : root.sectionInfo.integrity.defaultExpanded
            onToggled: root.integrityUser = expanded ? 0 : 1

          Column {
            id: integrityColumn
            width: parent.width
            spacing: Style.space(6)

            // Systemd Status Card (Clickable: Inspects / Resets Failed Units)
            readonly property var sysSummary: Model.systemdStatusSummary(root.doctorState ? root.doctorState.failed_units : [])

            Rectangle {
              id: sysStatusBox
              width: parent.width
              // Grows with the (wrapped) summary text; never a fixed height that forces elision.
              height: Math.max(Style.space(32), sysTextColumn.implicitHeight + Style.space(16))
              radius: Style.space(6)
              color: mouseSys.containsMouse
                ? (parent.sysSummary.ok ? tokens.alpha(root.success, 0.16) : tokens.alpha(tokens.dangerBase, 0.24))
                : (parent.sysSummary.ok ? tokens.alpha(root.success, 0.08) : tokens.alpha(tokens.dangerBase, 0.14))
              border.color: mouseSys.containsMouse
                ? (parent.sysSummary.ok ? root.success : tokens.dangerText)
                : (parent.sysSummary.ok ? tokens.alpha(root.success, 0.25) : tokens.alpha(tokens.dangerBase, 0.45))

              MouseArea {
                id: mouseSys
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.runTerminalCommand(root.resolveDoctorScriptCmd("systemd-inspector.sh"))
              }

              HoverTip {
                tip: integrityColumn.sysSummary.ok
                  ? I18n.t("Programs that run in the background, such as network or sound. Technical name: systemd units.")
                  : I18n.t("Programs that run in the background, such as network or sound. Click to see which ones failed and why. Technical name: systemd units.")
              }

              Row {
                anchors.fill: parent
                anchors.margins: Style.space(8)
                spacing: Style.space(8)

                DoctorIcon {
                  size: 16
                  name: integrityColumn.sysSummary.ok ? "emblem-default-symbolic" : "dialog-warning-symbolic"
                  tint: integrityColumn.sysSummary.ok ? root.success : tokens.dangerText
                  anchors.verticalCenter: parent.verticalCenter
                }

                Column {
                  id: sysTextColumn
                  width: parent.width - Style.space(16) - Style.space(8)
                  anchors.verticalCenter: parent.verticalCenter
                  spacing: 0

                  // Primary data (count + unit names): wraps to at most two lines; eliding is the
                  // last resort when the list is longer than that.
                  Text {
                    width: parent.width
                    text: integrityColumn.sysSummary.text
                    color: integrityColumn.sysSummary.ok ? root.success : tokens.dangerText
                    font.family: tokens.fontFamily
                    font.pixelSize: root.fsBody
                    font.bold: !integrityColumn.sysSummary.ok
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                  }

                  Text {
                    visible: !integrityColumn.sysSummary.ok
                    width: parent.width
                    text: I18n.t("Click to see why it failed")
                    color: tokens.dangerText
                    font.family: tokens.fontFamily
                    font.pixelSize: root.fsBody
                    wrapMode: Text.Wrap
                    maximumLineCount: 1
                    elide: Text.ElideRight
                  }
                }
              }
            }

            // SMART Storage Card
            readonly property var smartSummary: Model.smartStatusSummary(root.doctorState ? root.doctorState.smart : null)
            readonly property bool smartHasDevices: smartSummary.devices && smartSummary.devices.length > 0

            Rectangle {
              id: smartCardBox
              width: parent.width
              height: Math.max(Style.space(32), smartCardColumn.implicitHeight + Style.space(16))
              radius: Style.space(6)
              color: integrityColumn.smartSummary.critical
                ? tokens.alpha(tokens.dangerBase, 0.14)
                : (integrityColumn.smartSummary.warning ? tokens.alpha(root.warning, 0.12) : tokens.alpha(tokens.text, 0.05))
              border.color: integrityColumn.smartSummary.critical
                ? tokens.alpha(tokens.dangerBase, 0.45)
                : (integrityColumn.smartSummary.warning ? tokens.alpha(root.warning, 0.45) : tokens.outline)

              HoverTip { tip: I18n.t("The disk's built-in self-check. Technical name: SMART.") }

              Column {
                id: smartCardColumn
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Style.space(8)
                anchors.rightMargin: Style.space(8)
                spacing: Style.space(4)

                Row {
                  visible: !integrityColumn.smartHasDevices
                  width: parent.width
                  spacing: Style.space(8)

                  DoctorIcon {
                    size: 16
                    name: integrityColumn.smartSummary.available ? "drive-harddisk-symbolic" : "system-lock-screen-symbolic"
                    tint: integrityColumn.smartSummary.ok ? (integrityColumn.smartSummary.available ? root.success : root.textSecondary) : tokens.dangerText
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Text {
                    text: integrityColumn.smartSummary.text
                    color: integrityColumn.smartSummary.ok ? (integrityColumn.smartSummary.available ? root.success : root.textSecondary) : tokens.dangerText
                    font.family: tokens.fontFamily
                    font.pixelSize: root.fsBody
                    font.bold: !integrityColumn.smartSummary.ok
                    wrapMode: Text.WordWrap
                    width: parent.width - 24
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                Repeater {
                  model: integrityColumn.smartHasDevices ? integrityColumn.smartSummary.devices : []

                  Row {
                    required property var modelData
                    width: smartCardColumn.width
                    spacing: Style.space(8)

                    readonly property color diskColor: modelData.failing
                      ? tokens.dangerText
                      : (modelData.warning ? root.warning : root.success)

                    DoctorIcon {
                      size: 16
                      name: modelData.ok ? "drive-harddisk-symbolic" : "dialog-warning-symbolic"
                      tint: parent.diskColor
                      anchors.top: parent.top
                      anchors.topMargin: 1
                    }

                    Text {
                      text: modelData.line
                      color: parent.diskColor
                      font.family: tokens.fontFamily
                      font.pixelSize: root.fsBody
                      font.bold: !modelData.ok
                      wrapMode: Text.WordWrap
                      width: parent.width - 24
                    }
                  }
                }
              }
            }
          }
          }
        }
        }

        // -------------------------------------------------------------
        // Footer (fixed): 2x2 grid of equal buttons. "Full cleanup" is the only primary
        // button, and only while the overall status is critical or the user's own run is going.
        // -------------------------------------------------------------
        Column {
          id: footerColumn
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          spacing: root.sp3

          Divider { width: parent.width }

          Grid {
            id: footerGrid
            width: parent.width
            columns: 2
            columnSpacing: root.sp2
            rowSpacing: root.sp2
            readonly property real cellWidth: (width - columnSpacing) / 2

            FooterButton {
              id: btnCleanNow
              width: footerGrid.cellWidth
              primary: root.status === "critical" || root.isSanitizing
              iconName: root.isSanitizing ? "process-working-symbolic" : "edit-clear-all-symbolic"
              label: root.isSanitizing ? I18n.t("Cleaning...") : I18n.t("Full cleanup")
              tip: root.isSanitizing ? I18n.t("Cleaning your computer in the background...") : I18n.t("Removes caches, old logs and crash reports to free space.")
              cursor: root.isSanitizing ? Qt.WaitCursor : Qt.PointingHandCursor
              onActivated: root.startBackgroundSanitization()
            }

            FooterButton {
              id: btnDryRun
              width: footerGrid.cellWidth
              iconName: "view-reveal-symbolic"
              label: I18n.t("Preview cleanup")
              tip: I18n.t("Shows what a full cleanup would remove, without deleting anything. Technical name: dry run.")
              onActivated: root.runTerminalCommand("omarchy-doctor fix --dry-run")
            }

            FooterButton {
              id: btnDiagnose
              width: footerGrid.cellWidth
              iconName: "system-search-symbolic"
              label: I18n.t("Diagnose with AI")
              tip: I18n.t("Opens an AI assistant with the current findings so it can explain what is wrong and suggest fixes.")
              onActivated: root.diagnoseWithAi()
            }

            FooterButton {
              id: btnReport
              width: footerGrid.cellWidth
              iconName: "text-x-generic-symbolic"
              label: I18n.t("Open report")
              tip: I18n.t("Opens the full technical report.")
              onActivated: root.runTerminalCommand(root.resolveDoctorScriptCmd("omarchy-doctor-view.sh", "scan --full"))
            }
          }
        }
      }
    }
  }

  KeyboardPanel {
    id: usageSidePanel
    anchorItem: usageSideAnchor
    owner: root.barIdentity
    bar: root.bar
    open: root.opened && root.usageOpen && root.usagePlacement.mode === "side"
    centerOnBar: false
    focusTarget: usageViewSide
    margin: root.panelEdgeInset
    gap: root.usagePlacement.gap > 0 ? root.usagePlacement.gap : root.panelEdgeInset
    contentWidth: panel.fittedContentWidth(Style.space(Model.USAGE_PANEL_WIDTH))
    contentHeight: panel.fittedContentHeight(
      usageViewSide.naturalHeight,
      Model.cardMaxHeight(panel.screenH, panel.barThickness, root.panelEdgeInset))

    UsagePanel {
      id: usageViewSide
      anchors.fill: parent
      tokens: tokens
      tones: root.palette
      fsTitle: root.fsTitle
      fsBody: root.fsBody
      fsLabel: root.fsLabel
      sp1: root.sp1
      sp2: root.sp2
      sp3: root.sp3
      pad: tokens.padding
      viewState: usageCtl.viewState
      summary: usageCtl.summary
      programsByKey: usageCtl.programsByKey
      orderKeys: usageCtl.orderKeys
      maxima: usageCtl.maxima
      measuring: usageCtl.measuring
      sort: usageCtl.sort
      expandedKey: root.usageExpandedKey
      limits: usageCtl.limits
      capHeight: Model.cardMaxHeight(panel.screenH, panel.barThickness, root.panelEdgeInset)
      chromeHeight: panel.verticalContentInset
      footerText: Model.usageFooterText(usageCtl.viewState, usageCtl.ageMs, false)
      staleText: Model.usageStaleText(usageCtl.viewState, usageCtl.ageMs)
      errorInfo: usageCtl.errorInfo
      terminateState: usageCtl.terminateState
      hasConfirmTerminate: usageCtl.hasConfirmTerminate
      terminateInteracting: usageCtl.terminateInteracting
      onSortRequested: function(key) { usageCtl.setSortKey(key) }
      onToggleRequested: function(key) { root.usageExpandedKey = root.usageExpandedKey === key ? "" : key }
      onPauseToggled: function() { usageCtl.togglePause() }
      onBackRequested: function() { root.usageOpen = false }
      onRetryRequested: function() { usageCtl.retry() }
      onTerminalRequested: function() { root.runTerminalCommand(Quickshell.env("ORBITAL_DOCTOR_MEMORY_CMD") || Model.MEMORY_USERS_COMMAND) }
      onEscapePressed: function() { root.usageOpen = false }
      onTerminatePressed: function(targetId, targets, memoryBytes, estimated) { usageCtl.pressTerminate(targetId, targets, memoryBytes, estimated) }
      onStopServicePressed: function(targetId) { usageCtl.pressStopService(targetId) }
      onStartServicePressed: function(targetId) { usageCtl.pressStartService(targetId) }
      onCopyRequested: function(text) { root.copyText(text) }
      onTerminateCancelled: function(targetId) { usageCtl.cancelTerminate(targetId) }
      onTerminateDismissed: function(targetId) { usageCtl.dismissTerminate(targetId) }
    }
  }
}
