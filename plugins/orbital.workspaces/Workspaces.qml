import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Ui
import "WorkspacesModel.js" as WorkspacesModel

// Workspace Pager — each button shows a live miniature of the windows in that
// workspace, scaled proportionally to the monitor, positioned/sized to match
// their real on-screen layout, and labelled with the app's own icon so the
// pager actually tells you what's running instead of an arbitrary colour.
// Clicking a button switches to that workspace.
//
// Everything a chip shows (windows, occupancy, focus) comes from ONE
// consistent snapshot of Hyprland's own IPC (`hyprctl --batch` of monitors,
// workspaces and clients), reconciled by WorkspacesModel.js. The Quickshell
// Hyprland models (Hyprland.workspaces / focusedWorkspace / toplevels) are
// event-driven caches that can keep a destroyed workspace or a closed window
// after one lost event, so they are never consulted for drawing — only
// refreshed (and compared, to log drift) so other widgets heal too.
// The snapshot is refreshed on relevant raw events (debounced), on a short
// poll (window resizes emit no event) and re-verified on a slow reserve timer.
//
// Icon resolution (entryFor/iconSourceFor/iconIndex below) is copied from
// orbital.dock's Dock.qml, which already solved this exact problem for the
// same shell — see that file's own header comment for why a manual XDG icon
// scan is needed on top of Quickshell.iconPath (it silently misses
// com.mitchellh.ghostty and files-native on this machine).
//
// Colour derivation (appColor) is now only a fallback tint for apps with no
// resolvable icon, and a deterministic hash of the app class name → HSL hue.

BarWidget {
  id: root
  moduleName: "omarchy.workspaces"

  // ---------------------------------------------------------- monitor size
  // Used to compute the scale factor: thumb / monitor = miniature scale.
  // Falls back to sensible defaults if Hyprland.monitors isn't populated yet.
  readonly property real monitorW: {
    var ms = Hyprland.monitors && Hyprland.monitors.values
    return (ms && ms.length > 0 && ms[0].width > 0) ? ms[0].width : 1366
  }
  readonly property real monitorH: {
    var ms = Hyprland.monitors && Hyprland.monitors.values
    return (ms && ms.length > 0 && ms[0].height > 0) ? ms[0].height : 768
  }

  // --------------------------------------------------------- thumbnail size
  // The chip's height is hard-capped by the bar's own height (root.barSize,
  // ~26px by default) — anything taller gets silently clipped by the bar,
  // which is what made the very first version of this widget look like flat
  // colour blocks (the bezel and the workspace-number badge were being cut
  // off, invisible, never a rendering bug). So we size DOWN from the bar
  // height, not up from an arbitrary width like the original attempt did.
  readonly property real chipBezel: 2
  readonly property real chipH: root.barSize
  readonly property real thumbH: Math.max(8, chipH - chipBezel * 2)
  readonly property real thumbW: Math.round(thumbH * monitorW / monitorH)
  readonly property real thumbScale: thumbH / monitorH

  // Full chip footprint including the bezel, used to size the click target.
  readonly property real chipW: thumbW + chipBezel * 2

  // Corner radius of the workspace chip (not of the window rects inside).
  readonly property real chipRadius: Math.min(chipH / 2, Style.space(3))

  // ------------------------------------------------ deterministic app colour
  // Maps an app class string to a unique, visually distinct HSL colour.
  // The hash is a simple djb2 variant — cheap and collision-free enough for
  // the dozen-ish different app classes a user has open at once.
  function appColor(cls) {
    var s = String(cls || "unknown")
    var hash = 5381
    for (var i = 0; i < s.length; i++) {
      hash = ((hash << 5) + hash + s.charCodeAt(i)) & 0x7fffffff
    }
    // Spread hues across the full wheel; keep saturation and lightness
    // moderate so colours are distinct but don't scream.
    var hue = (hash % 360 + 360) % 360
    return Qt.hsla(hue / 360, 0.5, 0.52, 0.85)
  }

  // ------------------------------------------------------------ app icons
  // Copied from orbital.dock's Dock.qml (same shell, already-solved problem)
  // — resolves a window's app class to a real, themed icon file.
  function keyFor(cls) {
    var id = String(cls || "").trim().toLowerCase()
    if (id.slice(-8) === ".desktop") id = id.slice(0, -8)
    return id
  }

  function entryFor(id) {
    var apps = (DesktopEntries.applications && DesktopEntries.applications.values) || []
    for (var i = 0; i < apps.length; i++) {
      var candidate = apps[i]
      if (candidate && String(candidate.id || "").toLowerCase() === id) return candidate
    }
    return (DesktopEntries.heuristicLookup && DesktopEntries.heuristicLookup(id)) || null
  }

  function iconSourceFor(cls) {
    var entry = root.entryFor(root.keyFor(cls))
    var value = String((entry && entry.icon) || "")
    if (value.length === 0) return ""
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    var indexed = root.iconIndex[value]
    if (indexed) return Util.fileUrl(indexed)
    return Quickshell.iconPath(value, true)
  }

  // Same manual XDG icon scan as orbital.dock — Quickshell's own theme-chain
  // walk misses some real, installed icons (see file header comment).
  property var iconIndex: ({})
  property var pendingIconIndex: ({})

  function indexIconLine(path) {
    var value = String(path || "").trim()
    if (value.length === 0) return
    var slash = value.lastIndexOf("/")
    var file = slash >= 0 ? value.slice(slash + 1) : value
    var dot = file.lastIndexOf(".")
    var name = dot > 0 ? file.slice(0, dot) : file
    if (name.length > 0 && root.pendingIconIndex[name] === undefined)
      root.pendingIconIndex[name] = value
  }

  Process {
    id: iconIndexScan
    command: ["bash", "-c", [
      'dirs="$HOME/.icons $HOME/.local/share/icons";',
      'IFS=":"; for d in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do dirs="$dirs $d/icons"; done; unset IFS;',
      'for ext in svg png; do',
      '  for base in $dirs; do',
      '    [[ -d $base ]] && find "$base" \\( -path "*/apps/*" -o -path "*/devices/*" \\) -name "*.$ext" 2>/dev/null;',
      '  done;',
      '  find /usr/share/pixmaps -maxdepth 1 -name "*.$ext" 2>/dev/null;',
      'done'
    ].join(' ')]
    stdout: SplitParser { onRead: function(line) { root.indexIconLine(line) } }
    onStarted: root.pendingIconIndex = ({})
    onExited: { root.iconIndex = root.pendingIconIndex }
    Component.onCompleted: running = true
  }

  // ---------------------------------------------------- workspace list logic
  // Timing knobs of the resynchronisation (all in one place, none inline).
  readonly property int eventDebounceMs: 100
  readonly property int snapshotPollIntervalMs: 500
  readonly property int reserveCheckIntervalMs: 5000
  readonly property int snapshotTimeoutSeconds: 2

  // Reconciled state, replaced only when its signature changes so that an idle
  // desktop does not rebuild any chip.
  property var chipIds: WorkspacesModel.PERSISTENT_WORKSPACE_IDS.slice()
  property var chipStates: ({})
  property int focusedWorkspaceId: -1
  property string modelSignature: ""
  property var lastSnapshot: null
  property var lastReconciled: null

  function applySnapshot(snapshot) {
    var reconciled = WorkspacesModel.reconcile(snapshot)
    root.lastSnapshot = snapshot
    root.lastReconciled = reconciled
    var signature = WorkspacesModel.signature(reconciled)
    if (signature === root.modelSignature) return
    root.modelSignature = signature
    root.focusedWorkspaceId = reconciled.focusedId
    if (reconciled.ids.join(",") !== root.chipIds.join(",")) root.chipIds = reconciled.ids
    root.chipStates = reconciled.chips
  }

  function nextWorkspaceId() {
    var ids = root.chipIds
    var next = ids[ids.length - 1] + 1
    return next <= WorkspacesModel.MAX_WORKSPACE_ID ? next : 0
  }

  function focusWorkspace(id) {
    if (!root.bar) return
    root.bar.run("hyprctl dispatch " + Util.shellQuote("hl.dsp.focus({ workspace = \"" + id + "\" })"))
  }

  // Human-readable app name for a tooltip, preferring the .desktop entry's
  // display name over the raw window class (e.g. "Slack" not
  // "chrome-app.slack.com__client_-Default").
  function appLabel(cls) {
    var entry = root.entryFor(root.keyFor(cls))
    return (entry && entry.name) ? entry.name : String(cls || "?")
  }

  function windowLabelsFor(wsId) {
    var wins = root.windowsForWorkspace(wsId)
    var labels = []
    for (var i = 0; i < wins.length; i++) {
      labels.push(root.appLabel(wins[i].class || ""))
    }
    return labels.join(", ")
  }

  // ------------------------------------------------- snapshot + resync
  // Hyprland's IPC event stream has no dedicated "resize" event — dragging a
  // window's border doesn't fire movewindow, workspace, or anything else
  // Quickshell listens to, so the cached at/size goes stale until some
  // unrelated event happens to refresh it. Hence a short poll of the same
  // snapshot, on top of the event-driven refresh below.
  //
  // One `hyprctl --batch` call answers monitors, workspaces and clients
  // together, so they are mutually consistent. A watchdog terminates a hung
  // hyprctl so it can never wedge the poll (a Process that never exits would
  // otherwise block every later refresh).
  property bool snapshotQueued: false
  property int snapshotFailures: 0
  property string lastSnapshotText: ""

  function requestSnapshot() {
    if (snapshotProcess.running) {
      root.snapshotQueued = true
      return
    }
    snapshotProcess.running = true
    snapshotWatchdog.restart()
  }

  Timer {
    id: snapshotWatchdog
    interval: root.snapshotTimeoutSeconds * 1000
    repeat: false
    onTriggered: {
      if (!snapshotProcess.running) return
      console.warn("orbital.workspaces: hyprctl snapshot hung; terminating it")
      snapshotProcess.running = false
    }
  }

  function noteSnapshotFailure() {
    root.snapshotFailures++
    // Warn once per streak; the previous (last known good) state stays up.
    if (root.snapshotFailures === 1)
      console.warn("orbital.workspaces: could not read the Hyprland snapshot; keeping the last state")
  }

  Process {
    id: snapshotProcess
    command: ["hyprctl", "--batch", "j/monitors ; j/workspaces ; j/clients"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        // Idle desktop: identical output as last tick, nothing to parse or
        // reconcile (this is what keeps the 500 ms poll nearly free).
        if (text.length > 0 && text === root.lastSnapshotText) {
          root.snapshotFailures = 0
          return
        }
        var snapshot = WorkspacesModel.parseSnapshot(text)
        if (snapshot === null) {
          root.lastSnapshotText = ""
          root.noteSnapshotFailure()
          return
        }
        root.lastSnapshotText = text
        root.snapshotFailures = 0
        root.applySnapshot(snapshot)
      }
    }
    onExited: {
      snapshotWatchdog.stop()
      if (!root.snapshotQueued) return
      root.snapshotQueued = false
      // Deferred: the process still reports running while it signals exit.
      Qt.callLater(root.requestSnapshot)
    }
  }

  Timer {
    interval: root.snapshotPollIntervalMs
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.requestSnapshot()
  }

  // Ask Quickshell's cached Hyprland models to re-read the truth (they are
  // shared with other widgets) and take a fresh snapshot for our own chips.
  function resync() {
    Hyprland.refreshMonitors()
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
    root.requestSnapshot()
  }

  // Raw events that can change what the chips show. A burst (closing a window
  // fires several events) collapses into a single resync.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event && WorkspacesModel.isRelevantEvent(event.name)) eventDebounce.restart()
    }
  }

  Timer {
    id: eventDebounce
    interval: root.eventDebounceMs
    repeat: false
    onTriggered: root.resync()
  }

  // Reserve: even if an event never arrives, compare the cached Hyprland
  // model with the snapshot and log + heal any drift. The refresh itself is a
  // cheap IPC round-trip; it runs every time so the shared cache keeps
  // converging for the other widgets too.
  function cachedWorkspaceIds() {
    var ids = []
    var values = Hyprland.workspaces ? Hyprland.workspaces.values : []
    for (var i = 0; i < values.length; i++) ids.push(values[i].id)
    return ids
  }

  function verifyAgainstHyprlandCache() {
    if (root.lastReconciled !== null && root.lastSnapshot !== null) {
      var focused = Hyprland.focusedWorkspace
      var drift = WorkspacesModel.detectDrift(root.lastReconciled, root.lastSnapshot, {
        workspaceIds: root.cachedWorkspaceIds(),
        focusedId: focused ? focused.id : -1
      })
      if (drift.length > 0)
        console.warn("orbital.workspaces: Hyprland model drift (" + drift.join("; ") + "); resyncing")
    }
    root.resync()
  }

  Timer {
    interval: root.reserveCheckIntervalMs
    running: true
    repeat: true
    onTriggered: root.verifyAgainstHyprlandCache()
  }

  // ------------------------------------------- window list helpers
  // Windows of one chip, from the reconciled snapshot (never from a cache).
  function windowsForWorkspace(wsId) {
    var state = root.chipStates[wsId]
    return state ? state.windows : []
  }

  // ------------------------------------------------------- drag-to-swap
  // Press a chip and it focuses, exactly as before — then keep moving past
  // dragThreshold and the chip's own pixels lift off as a ghost that follows
  // the cursor along the bar strip, while the chip under the cursor lights up
  // as the drop target. Releasing swaps the two workspaces' windows through
  // Hyprland IPC; releasing anywhere else cancels. Plain clicks are untouched.
  //
  // The drag overlay below sits above WidgetButton (which therefore never sees
  // the left button) and replicates its press/tooltip contract one-to-one, plus
  // press-move-release for drag-to-swap. Right/middle clicks still fall through.
  // The drop handler delegates to swapWorkspaces, which shells out to the
  // companion script — that is also how the drop path is verified headlessly,
  // since the testbed VM has no working mouse (bar widgets are not reachable
  // through `shell call`, only panels/overlays are).
  readonly property real dragThreshold: 8
  property int dragSourceId: -1
  property int dropTargetId: -1
  property bool dragging: false
  property var dragPressPos: null

  function swapWorkspaces(arg) {
    // One flexible argument (the shell IPC passes a single string): "2 4",
    // "2,4", "[2, 4]", or an [a, b] array from the drop handler below.
    var a = -1, b = -1
    if (arg !== undefined && arg !== null) {
      if (typeof arg === "object") {
        if (Array.isArray(arg) && arg.length >= 2) { a = Number(arg[0]); b = Number(arg[1]) }
        else { a = Number(arg.a); b = Number(arg.b) }
      } else {
        var m = String(arg).match(/(-?\d+)[^\d-]+(-?\d+)/)
        if (m) { a = Number(m[1]); b = Number(m[2]) }
      }
    }
    if (!(a > 0) || !(b > 0) || a === b) return
    // The move sequence itself lives in the companion script so it stays
    // testable headlessly (the testbed VM has no working mouse); the script
    // re-validates and no-ops when there is nothing to swap.
    if (root.bar) {
      root.bar.run(Quickshell.env("HOME")
        + "/.config/omarchy/plugins/orbital.workspaces/orbital-workspace-swap "
        + a + " " + b)
    }
  }

  function updateDropTarget(rx, ry) {
    var target = root.pressTargetAt(rx, ry)
    root.dropTargetId = (target === root.dragSourceId) ? -1 : target
  }

  // Chip hit-test in widget-root coordinates. Shared by the drop tracker above
  // and by claimsPress below; returns the workspace id under the point or -1.
  function pressTargetAt(rx, ry) {
    for (var i = 0; i < wsRepeater.count; i++) {
      var it = wsRepeater.itemAt(i)
      if (!it) continue
      var p = it.mapFromItem(root, rx, ry)
      if (p.x >= 0 && p.y >= 0 && p.x < it.width && p.y < it.height) return it.modelData
    }
    return -1
  }

  // Asked by the bar's slot drag handler before it grabs a press: a press that
  // starts on a chip belongs to chip drag-to-swap, never to widget rearranging.
  // Widgets without this hook keep the old behavior (press grabs for the bar).
  function claimsPress(rx, ry) {
    return root.pressTargetAt(rx, ry) !== -1
  }

  function endDrag(commit) {
    if (commit && root.dropTargetId > 0) root.swapWorkspaces([root.dragSourceId, root.dropTargetId])
    root.dragging = false
    root.dragSourceId = -1
    root.dropTargetId = -1
    root.dragPressPos = null
    dragGhost.visible = false
  }

  // The drag ghost: the dragged chip's own pixels, floating above the bar
  // strip. Stays inside the bar window (which clips anything outside it), so
  // it slides along the strip rather than following the cursor off-bar.
  Image {
    id: dragGhost
    visible: false
    z: 1000
    smooth: true
    asynchronous: false
    fillMode: Image.PreserveAspectFit
  }

  // ----------------------------------------------------------------- layout
  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)

  implicitWidth: grid.implicitWidth + trailingGap
  implicitHeight: grid.implicitHeight

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : root.chipIds.length + (root.nextWorkspaceId() > 0 ? 1 : 0)
    columnSpacing: root.vertical ? 0 : Style.space(2)
    rowSpacing: root.vertical ? Style.space(2) : 0

    Repeater {
      id: wsRepeater
      model: root.chipIds

      Item {
        id: wsItem
        required property int modelData

        // One reconciled state per chip (see WorkspacesModel.reconcile):
        // occupancy and focus are plain facts of the latest Hyprland
        // snapshot, so a chip can never be focused twice or keep a window
        // that Hyprland no longer reports.
        readonly property var chipState: root.chipStates[modelData] || null
        readonly property bool occupied: chipState !== null && chipState.occupied
        readonly property bool focused: chipState !== null && chipState.focused

        // Window list refreshed only when this chip's own signature changes,
        // so the poll does not rebuild miniatures of untouched chips.
        readonly property string chipSignature: chipState !== null ? chipState.signature : ""
        property var windows: []
        onChipSignatureChanged: windows = (chipState !== null) ? chipState.windows : []
        Component.onCompleted: windows = (chipState !== null) ? chipState.windows : []

        // The chip is wider than it is tall (16:9-ish) but never taller than
        // the bar itself — see chipH/thumbH above.
        implicitWidth: button.implicitWidth
        implicitHeight: button.implicitHeight

        // Invisible click target that covers the chip area.
        WidgetButton {
          id: button
          bar: root.bar
          text: ""
          labelVisible: false
          hasVisualContent: true
          // A few extra px of click target beyond the chip's own bezel.
          fixedWidth: root.chipW + 4
          fixedHeight: root.barSize
          tooltipText: wsItem.occupied ? root.windowLabelsFor(wsItem.modelData) : ""
          onPressed: function() { root.focusWorkspace(wsItem.modelData) }
        }

        // ------------------------------------------------ workspace chip
        Rectangle {
          id: chip
          anchors.centerIn: parent
          width: root.chipW
          height: root.chipH
          radius: root.chipRadius
          // Dimmed while it is being dragged (its pixels travel as the ghost).
          opacity: (root.dragging && root.dragSourceId === wsItem.modelData) ? 0.35 : 1

          // Background: a translucent tint of the foreground colour, not a
          // flat Color.background fill — the bar's own background usually
          // *is* Color.background, so filling the chip with the exact same
          // colour made the bezel invisible against it no matter the size.
          // A translucent tint always contrasts a little, regardless of theme.
          color: wsItem.focused
            ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.22)
            : Qt.rgba(button.foreground.r, button.foreground.g, button.foreground.b,
                      wsItem.occupied ? 0.10 : 0.05)

          // Always-visible border so chips stay legible as separate tiles —
          // this is what stops a two-window (tiled) workspace from reading
          // as two unrelated workspace buttons. Accent + thicker when focused
          // or when hovered as a drop target mid-drag.
          border.width: (wsItem.focused || root.dropTargetId === wsItem.modelData) ? 2 : 1
          border.color: (wsItem.focused || root.dropTargetId === wsItem.modelData)
            ? Color.accent
            : Qt.rgba(button.foreground.r, button.foreground.g, button.foreground.b, 0.32)

          Behavior on color { ColorAnimation { duration: 120 } }
          Behavior on border.color { ColorAnimation { duration: 120 } }

          // ------------------------------------------ window miniatures
          // Clip so window rects can't overflow the chip.
          Item {
            id: miniature
            anchors.centerIn: parent
            width: root.thumbW
            height: root.thumbH
            clip: true

            // Rebuilt only when this chip's snapshot signature changes.
            Repeater {
              model: wsItem.windows

              Rectangle {
                required property var modelData  // hyprctl client object

                readonly property var geo: modelData
                readonly property var at: geo ? geo.at : null
                readonly property var sz: geo ? geo.size : null
                readonly property bool valid: at && sz && sz[0] > 0 && sz[1] > 0

                visible: valid

                // Scale monitor coordinates to thumbnail coordinates, then
                // inset by half a pixel gap on each side so adjacent/tiled
                // windows (and a single maximized window against the chip
                // bezel) always show a hairline seam instead of fusing into
                // one undifferentiated colour block.
                readonly property real gap: 1
                x: valid ? Math.round(at[0] * root.thumbScale) + gap : 0
                y: valid ? Math.round(at[1] * root.thumbScale) + gap : 0
                width:  valid ? Math.max(2, Math.round(sz[0] * root.thumbScale) - gap * 2) : 0
                height: valid ? Math.max(2, Math.round(sz[1] * root.thumbScale) - gap * 2) : 0

                readonly property color baseColor: root.appColor(geo ? (geo.class || "") : "")

                radius: 2
                // Faint tint (not the loud full-strength hue from before) —
                // now just a background so a window keeps *some* identity
                // even before its icon loads, or if it has none. The icon
                // below is what actually says "what's running".
                color: Qt.rgba(baseColor.r, baseColor.g, baseColor.b, 0.35)

                // Thin inner border so touching windows stay distinguishable.
                border.width: 1
                border.color: Qt.rgba(0, 0, 0, 0.3)

                readonly property string iconSource: root.iconSourceFor(geo ? geo.class : "")
                readonly property real iconSize: Math.min(width, height) - 4

                // Only draw the icon if it actually fits with some padding —
                // a sliver of a tiled window falls back to the plain tint.
                Image {
                  anchors.centerIn: parent
                  visible: parent.iconSource.length > 0 && parent.iconSize >= 8
                  source: parent.iconSource
                  sourceSize.width: Math.round(parent.iconSize)
                  sourceSize.height: Math.round(parent.iconSize)
                  width: Math.round(parent.iconSize)
                  height: Math.round(parent.iconSize)
                  fillMode: Image.PreserveAspectFit
                  smooth: true
                  asynchronous: true
                }
              }
            }
          }

          // Workspace number — small badge in the bottom-right corner of the
          // chip. Sits on its own opaque backdrop (not bare text) so it stays
          // legible over any window colour underneath. Must stay fully inside
          // the chip: the chip already equals root.barSize, so anything that
          // pokes outside gets clipped by the bar itself (the bug that made
          // the very first version invisible).
          Rectangle {
            id: numberBadge
            anchors {
              right: parent.right
              bottom: parent.bottom
              margins: 1
            }
            width: numberLabel.implicitWidth + 4
            height: numberLabel.implicitHeight + 2
            radius: height / 2
            color: wsItem.focused ? Color.accent : Color.background
            border.width: 1
            border.color: Qt.rgba(button.foreground.r, button.foreground.g, button.foreground.b, 0.25)

            Text {
              id: numberLabel
              anchors.centerIn: parent
              text: wsItem.modelData === 10 ? "0" : String(wsItem.modelData)
              textFormat: Text.PlainText
              color: wsItem.focused ? Color.background : button.foreground
              font.family: button.fontFamily
              font.pixelSize: Math.max(7, Style.font.bodySmall - 3)
              font.bold: wsItem.focused
            }
          }
        }

        // Drag overlay: above WidgetButton (which never sees the left button)
        // and replicating its press/tooltip contract one-to-one, plus
        // press-move-release for drag-to-swap. Right/middle clicks fall through.
        MouseArea {
          id: dragArea
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onEntered: {
            if (root.bar) root.bar.showTooltip(button, button.tooltipText)
          }
          onExited: {
            if (root.bar) root.bar.hideTooltip(button)
          }
          onPressed: function(mouse) {
            if (root.dragging) return
            root.focusWorkspace(wsItem.modelData)
            root.dragPressPos = { x: mouse.x, y: mouse.y }
            root.dragSourceId = wsItem.modelData
          }
          onPositionChanged: function(mouse) {
            if (root.dragSourceId !== wsItem.modelData || root.dragPressPos === null) return
            var dx = mouse.x - root.dragPressPos.x
            var dy = mouse.y - root.dragPressPos.y
            if (!root.dragging) {
              if (Math.sqrt(dx * dx + dy * dy) < root.dragThreshold) return
              root.dragging = true
              dragGhost.width = chip.width
              dragGhost.height = chip.height
              chip.grabToImage(function(result) {
                if (root.dragging && root.dragSourceId === wsItem.modelData && result && result.url) {
                  dragGhost.source = result.url
                  dragGhost.visible = true
                }
              })
            }
            var rp = dragArea.mapToItem(root, mouse.x, mouse.y)
            if (root.vertical) {
              dragGhost.x = grid.x + (grid.width - dragGhost.width) / 2
              dragGhost.y = Math.max(grid.y, Math.min(rp.y - dragGhost.height / 2, grid.y + grid.height - dragGhost.height))
            } else {
              dragGhost.x = Math.max(grid.x, Math.min(rp.x - dragGhost.width / 2, grid.x + grid.width - dragGhost.width))
              dragGhost.y = grid.y + (grid.height - dragGhost.height) / 2
            }
            root.updateDropTarget(rp.x, rp.y)
          }
          onReleased: function(mouse) {
            if (root.dragging && root.dragSourceId === wsItem.modelData) root.endDrag(true)
            else if (root.dragSourceId === wsItem.modelData) root.dragSourceId = -1
            root.dragPressPos = null
          }
          onCanceled: {
            root.dragPressPos = null
            if (root.dragSourceId === wsItem.modelData) root.endDrag(false)
          }
        }
      }
    }

    // "+" button — creates / jumps to the next workspace.
    Item {
      visible: root.nextWorkspaceId() > 0
      implicitWidth: plusButton.implicitWidth
      implicitHeight: plusButton.implicitHeight

      WidgetButton {
        id: plusButton
        bar: root.bar
        text: ""
        labelVisible: false
        hasVisualContent: true
        fixedWidth: root.chipW + 4
        fixedHeight: root.barSize
        onPressed: function() { root.focusWorkspace(root.nextWorkspaceId()) }
      }

      Text {
        anchors.centerIn: parent
        text: "+"
        textFormat: Text.PlainText
        color: plusButton.foreground
        opacity: 0.45
        font.family: plusButton.fontFamily
        font.pixelSize: Style.font.body
      }
    }
  }
}
