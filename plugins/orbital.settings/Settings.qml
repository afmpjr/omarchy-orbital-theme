import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Ui
import "../orbital.ui" as OrbitalUi

// Orbital Settings applies and persists each choice as it is selected:
// nothing waits for confirmation. "Reload Hyprland" only re-reads the
// Hyprland config, without restarting the shell or closing this panel.

Item {
  id: root

  property bool opened: false
  property bool settingsLoaded: false
  property string settingsOutput: ""
  property int sectionIndex: 0
  property string statusText: ""
  property var changeQueue: []
  property var activeChange: null

  property color background: Color.menu.background
  property color foreground: Color.menu.text
  property color border: Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(1)))
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.family

  property string pAccent: "blue"
  property string pAccentCustom: ""
  property string pBar: "orbital.floating-bar"
  property string pBarPos: "bottom"
  property bool pTransparent: false
  property bool pDivider: true
  property bool pLock: true
  property string pKeyboard: "us"
  property string pWallpaper: ""
  property string pAvatarMode: "keep"
  property string pAvatarPath: ""
  property string pGaps: "8,12"
  property string pShortcutStyle: "default"
  property bool pResetPins: false
  property bool pPinsBackup: false
  property bool confirmResetPins: false
  readonly property string spacesInstallCmd: "omarchy plugin add https://github.com/tornikegomareli/omarchy-spaces"
  property string pWorkspaceProvider: "orbital.workspaces"
  property bool pSpacesInstalled: false
  readonly property string overviewInstallCmd: "git clone https://github.com/afmpjr/orbital-hyprtasking && cd orbital-hyprtasking && bash scripts/build.sh"
  property bool pOverviewInstalled: false
  property bool pOverviewEnabled: false
  property string pOverviewLayout: "auto"
  property string pOverviewHotkey: "SUPER + TAB"
  property bool pMacosPreset: false

  function tr(s) { return OrbitalUi.OrbitalI18n.t(s) }

  readonly property var sections: [
    { id: "accent", label: "Accent", icon: "preferences-desktop-appearance-symbolic" },
    { id: "bar", label: "Bar", icon: "emblem-system-symbolic" },
    { id: "barpos", label: "Position", icon: "pan-end-symbolic" },
    { id: "widgets", label: "Widgets", icon: "application-x-executable-symbolic" },
    { id: "keyboard", label: "Keyboard", icon: "preferences-desktop-keyboard-shortcuts-symbolic" },
    { id: "wallpaper", label: "Wallpaper", icon: "image-missing-symbolic" },
    { id: "avatar", label: "Avatar", icon: "system-lock-screen-symbolic" },
    { id: "transparency", label: "Transparency", icon: "media-playback-pause-symbolic" },
    { id: "gaps", label: "Gaps", icon: "system-reboot-symbolic" },
    { id: "extras", label: "Extras", icon: "system-shutdown-symbolic" }
  ]

  readonly property var swatches: [
    { name: "blue", color: "#39A9FF" }, { name: "indigo", color: "#3939FF" },
    { name: "purple", color: "#9539FF" }, { name: "lilac", color: "#CE39FF" },
    { name: "magenta", color: "#FF39EF" }, { name: "pink", color: "#FF39AC" },
    { name: "rose", color: "#FF395A" }, { name: "red", color: "#FF3939" },
    { name: "orange", color: "#FF8C39" }, { name: "amber", color: "#FFC439" },
    { name: "lime", color: "#ACFF39" }, { name: "green", color: "#39FF8C" },
    { name: "mint", color: "#39FFBD" }, { name: "teal", color: "#39FFEE" },
    { name: "cyan", color: "#39DEFF" }, { name: "white", color: "#FFFFFF" },
    { name: "gray", color: "#9E9E9E" }, { name: "black", color: "#0A0A0A" }
  ]

  function open(payloadJson) {
    root.opened = true
    root.loadSettings()
    lockFile.reload()
    try {
      var p = JSON.parse(payloadJson || "{}")
      if (p && p.section) {
        for (var i = 0; i < sections.length; i++) {
          if (sections[i].id === p.section) { root.sectionIndex = i; break }
        }
      }
    } catch (e) {}
  }
  function close() { root.opened = false }
  function toggle(payloadJson) { if (root.opened) root.close(); else root.open(payloadJson) }

  function focusSection(index) {
    var row = sectionRows.itemAt(index)
    if (row && row.visible && row.enabled) {
      root.sectionIndex = index
      row.forceActiveFocus()
    }
  }

  function moveKeyboardFocus(current, forward) {
    var target = current.nextItemInFocusChain(forward)
    var attempts = 0
    while (target && target !== current && attempts < 100) {
      if (target.keyboardTarget === true && target.visible && target.enabled) {
        target.forceActiveFocus()
        return
      }
      target = target.nextItemInFocusChain(forward)
      attempts++
    }
  }

  function moveGridFocus(current, repeater, index, columns, count, key) {
    if (count <= 0) return
    var row = Math.floor(index / columns)
    var column = index % columns
    var nextRow = row
    var nextColumn = column
    if (key === Qt.Key_Left) nextColumn = Math.max(0, column - 1)
    else if (key === Qt.Key_Right) nextColumn = Math.min(columns - 1, column + 1)
    else if (key === Qt.Key_Up) nextRow = Math.max(0, row - 1)
    else if (key === Qt.Key_Down) nextRow = Math.min(Math.ceil(count / columns) - 1, row + 1)
    var rowLength = Math.min(columns, count - nextRow * columns)
    var nextIndex = nextRow * columns + Math.min(nextColumn, rowLength - 1)
    if (nextIndex === index) return
    var target = repeater.itemAt(nextIndex)
    if (target && target.visible && target.enabled) target.forceActiveFocus()
  }

  function loadSettings() {
    root.settingsLoaded = false
    root.settingsOutput = ""
    root.statusText = "Loading current settings..."
    settingsProc.command = [installedPath("orbital.settings/orbital-settings-state")]
    settingsProc.running = true
  }

  FileView {
    id: lockFile
    path: Quickshell.env("HOME") + "/.local/state/omarchy/orbital-widgets-lock"
    printErrors: false
    onLoaded: root.pLock = text().trim() !== "0"
    onLoadFailed: root.pLock = true
  }

  function installedPath(rel) {
    return Quickshell.env("HOME") + "/.config/omarchy/plugins/" + rel
  }

  function setPreference(key, value) {
    if (!root.settingsLoaded) return
    value = String(value)
    switch (key) {
      case "accent":
        if (value.charAt(0) === "#") { root.pAccent = ""; root.pAccentCustom = value.slice(1).toUpperCase() }
        else { root.pAccent = value; root.pAccentCustom = "" }
        break
      case "bar": root.pBar = value; break
      case "bar-position": root.pBarPos = value; break
      case "transparency": root.pTransparent = value === "true"; break
      case "divider": root.pDivider = value === "true"; break
      case "widget-lock": root.pLock = value === "true"; break
      case "keyboard": root.pKeyboard = value; break
      case "wallpaper": if (value.length > 0) root.pWallpaper = value; break
      case "avatar":
        if (value === "keep") { root.pAvatarMode = "keep"; root.pAvatarPath = "" }
        else if (value === "github") root.pAvatarMode = "github"
        else if (value === "clear") root.pAvatarMode = "clear"
        else if (value.indexOf("file:") === 0) { root.pAvatarMode = "file"; root.pAvatarPath = value.slice(5) }
        break
      case "gaps": root.pGaps = value; break
      case "shortcuts": root.pShortcutStyle = value; break
      case "workspace-provider": root.pWorkspaceProvider = value; break
      case "overview": root.pOverviewEnabled = value === "true"; break
      case "overview-layout": root.pOverviewLayout = value; break
      case "overview-hotkey": root.pOverviewHotkey = value; break
      case "reset-pins": root.pResetPins = value === "true"; break
      case "restore-pins": break // no local option state; the change script restores the file
    }
    var queue = root.changeQueue.slice()
    queue.push({ key: key, value: value })
    root.changeQueue = queue
    root.processNextChange()
  }

  function processNextChange() {
    if (changeProc.running || root.changeQueue.length === 0) return
    var queue = root.changeQueue.slice()
    root.activeChange = queue.shift()
    root.changeQueue = queue
    changeProc.command = [installedPath("orbital.settings/orbital-settings-change"), root.activeChange.key, root.activeChange.value]
    changeProc.running = true
  }

  function applyAccentLive(name) {
    root.setPreference("accent", name)
  }

  function applyCustomHex(hex) {
    if (!/^[0-9a-fA-F]{6}$/.test(hex)) { root.statusText = "Enter six hexadecimal digits."; return }
    root.setPreference("accent", "#" + hex)
  }

  function copySpacesCommand() {
    Quickshell.execDetached(["wl-copy", "--", root.spacesInstallCmd])
    root.statusText = root.tr("External install command copied.")
  }

  function copyOverviewCommand() {
    Quickshell.execDetached(["wl-copy", "--", root.overviewInstallCmd])
    root.statusText = root.tr("External install command copied.")
  }

  function reloadHyprland() {
    if (!root.settingsLoaded || applyProc.running || changeProc.running || root.changeQueue.length > 0) return
    root.statusText = "Reloading Hyprland..."
    applyProc.command = [installedPath("orbital.settings/orbital-settings-apply")]
    applyProc.running = true
  }

  Process {
    id: settingsProc
    stdout: SplitParser {
      onRead: function(line) { root.settingsOutput += String(line || "") }
    }
    onExited: function(code) {
      if (code !== 0) {
        root.statusText = "Could not read current settings. Reload is disabled."
        return
      }
      try {
        var state = JSON.parse(root.settingsOutput)
        if (!state || !state.bar || !state.barPos || !state.keyboard || !state.gaps)
          throw new Error("Incomplete settings state")
        root.pAccent = String(state.accent || "")
        root.pAccentCustom = String(state.accentCustom || "")
        root.pBar = String(state.bar)
        root.pBarPos = String(state.barPos)
        root.pTransparent = state.transparent === true
        root.pDivider = state.divider === true
        root.pLock = state.locked !== false
        root.pKeyboard = String(state.keyboard)
        root.pWallpaper = String(state.wallpaper || "")
        root.pGaps = String(state.gaps)
        root.pShortcutStyle = String(state.shortcutStyle || (state.windowsKeys ? "windows" : "default"))
        root.pWorkspaceProvider = String(state.workspaceProvider || "orbital.workspaces")
        root.pSpacesInstalled = state.spacesInstalled === true
        root.pOverviewInstalled = state.overviewInstalled === true
        root.pOverviewEnabled = state.overviewEnabled === true
        root.pOverviewLayout = String(state.overviewLayout || "auto")
        root.pOverviewHotkey = String(state.overviewHotkey || "SUPER + TAB")
        root.pMacosPreset = state.macosPreset === true
        root.pAvatarMode = "keep"
        root.pAvatarPath = ""
        root.pResetPins = false
        root.pPinsBackup = state.pinsBackup === true
        root.confirmResetPins = false
        root.settingsLoaded = true
        root.statusText = "Choices save and apply immediately."
        Qt.callLater(function() { root.focusSection(root.sectionIndex) })
      } catch (e) {
        root.statusText = "Could not read current settings. Reload is disabled."
      }
    }
  }

  Process {
    id: changeProc
    stdout: SplitParser {
      onRead: function(line) { root.statusText = String(line || "").trim() }
    }
    stderr: SplitParser {
      onRead: function(line) { root.statusText = String(line || "").trim() }
    }
    onExited: function(code) {
      var pinsChanged = root.activeChange
        && (root.activeChange.key === "reset-pins" || root.activeChange.key === "restore-pins")
        && code === 0
      if (code === 0) {
        if (root.activeChange && root.activeChange.key === "reset-pins") root.pResetPins = false
      } else {
        root.statusText = "Could not save that choice; restoring saved preferences."
        if (root.changeQueue.length === 0) root.loadSettings()
      }
      root.activeChange = null
      Qt.callLater(root.processNextChange)
      // Re-read state so the pins-backup row reflects the new snapshot; only when
      // nothing else is queued, so a reload never overtakes a pending change.
      if (pinsChanged && root.changeQueue.length === 0) root.loadSettings()
    }
  }

  Process {
    id: applyProc
    stdout: SplitParser {
      onRead: function(line) {
        var s = String(line || "").trim()
        if (s.length > 0) root.statusText = s
      }
    }
    onExited: function(code) {
      root.statusText = code === 0 ? "Hyprland reloaded. Setup remains open." : "Reload failed (code " + code + ")."
    }
  }

  // Destructive actions confirm first and never run on open: the dialog only
  // sends reset-pins after an explicit Reset, Cancel/Esc/outside-click drops it.
  OrbitalUi.OrbitalDialog {
    opened: root.confirmResetPins
    layerNamespace: "orbital-settings-reset-pins"
    tone: "danger"
    title: "Reset dock pins?"
    message: "This replaces your custom pinned apps with the default set. Your current pins are saved as a backup first, so you can restore them below."
    defaultButton: 0
    buttons: [
      { id: "cancel", label: "Cancel", role: "neutral" },
      { id: "reset", label: "Reset pins", role: "danger" }
    ]
    onActivated: function(id) {
      root.confirmResetPins = false
      if (id === "reset") root.setPreference("reset-pins", "true")
    }
    onDismissed: root.confirmResetPins = false
  }

  property var wallpapers: []
  property var pendingWalls: []
  Process {
    id: wallScan
    command: ["bash", "-c", 'd1="$HOME/.config/omarchy/themes/orbital/backgrounds"; d2="$HOME/Pictures"; for d in "$d1" "$d2"; do [[ -d $d ]] && find "$d" -maxdepth 2 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) 2>/dev/null; done | head -8']
    stdout: SplitParser {
      onRead: function(line) {
        var v = String(line || "").trim()
        if (v.length > 0) root.pendingWalls.push(v)
      }
    }
    onStarted: root.pendingWalls = []
    onExited: root.wallpapers = root.pendingWalls
  }

  component SideRow: Rectangle {
    id: sideRow
    required property string label
    required property string iconName
    property int rowIdx: -1
    readonly property bool keyboardTarget: true
    signal activated()
    activeFocusOnTab: true
    width: parent ? parent.width : 0
    height: Style.space(34)
    radius: Style.space(8)
    color: root.sectionIndex === rowIdx
      ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.22)
      : (sideMouse.containsMouse
        ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent")
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        root.close()
        event.accepted = true
      } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
        root.focusSection(Math.max(0, Math.min(root.sections.length - 1, rowIdx + (event.key === Qt.Key_Up ? -1 : 1))))
        event.accepted = true
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
        sideRow.activated()
        event.accepted = true
      }
    }
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: "transparent"
      border.width: sideRow.activeFocus ? 2 : 0
      border.color: Color.accent
      z: 1
    }
    Row {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(10)
      Image {
        width: Style.space(16)
        height: Style.space(16)
        anchors.verticalCenter: parent.verticalCenter
        fillMode: Image.PreserveAspectFit
        source: OrbitalUi.OrbitalIcons.file(sideRow.iconName)
      }
      Text {
        width: parent.width - Style.space(46)
        anchors.verticalCenter: parent.verticalCenter
        text: sideRow.label
        textFormat: Text.PlainText
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
    }
    MouseArea {
      id: sideMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: sideRow.activated()
    }
  }

  component OptionRow: Rectangle {
    id: optRow
    required property string label
    property string sub: ""
    property bool selected: false
    property bool isSwitch: false
    property bool switchOn: false
    readonly property bool keyboardTarget: true
    signal activated()
    activeFocusOnTab: true
    width: parent ? parent.width : 0
    height: optSub.visible ? Style.space(52) : Style.space(38)
    radius: Style.space(8)
    opacity: optRow.enabled ? 1 : 0.45
    color: optRow.selected
      ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.16)
      : (optMouse.containsMouse
        ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08) : "transparent")
    border.width: optRow.activeFocus ? 3 : (optRow.selected ? 2 : 0)
    border.color: optRow.activeFocus ? root.foreground : Color.accent
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        root.close()
        event.accepted = true
      } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
        root.moveKeyboardFocus(optRow, event.key === Qt.Key_Down)
        event.accepted = true
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
        optRow.activated()
        event.accepted = true
      }
    }
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: "transparent"
      border.width: optRow.activeFocus ? 2 : 0
      border.color: Color.accent
      z: 1
    }
    Column {
      anchors.left: parent.left
      anchors.right: switchWidget.left
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(10)
      spacing: 0
      Text {
        width: parent.width
        text: optRow.label
        textFormat: Text.PlainText
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        elide: Text.ElideRight
      }
      Text {
        id: optSub
        width: parent.width
        visible: optRow.sub.length > 0
        text: optRow.sub
        textFormat: Text.PlainText
        color: root.foreground
        opacity: 0.55
        font.family: root.fontFamily
        font.pixelSize: Math.max(7, Style.font.bodySmall - 3)
        elide: Text.ElideRight
      }
    }
    Rectangle {
      id: switchWidget
      visible: optRow.isSwitch
      width: Style.space(38)
      height: Style.space(22)
      anchors.right: parent.right
      anchors.rightMargin: Style.space(10)
      anchors.verticalCenter: parent.verticalCenter
      radius: height / 2
      color: optRow.switchOn ? Color.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
      Behavior on color { ColorAnimation { duration: 120 } }
      Rectangle {
        width: Style.space(16)
        height: Style.space(16)
        radius: width / 2
        color: "white"
        anchors.verticalCenter: parent.verticalCenter
        x: optRow.switchOn ? parent.width - width - 3 : 3
        Behavior on x { NumberAnimation { duration: 120 } }
      }
    }
    MouseArea {
      id: optMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: optRow.activated()
    }
  }

  component SectionTitle: Text {
    required property string label
    text: label
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    font.bold: true
  }

  component SwatchButton: Rectangle {
    id: swBtn
    required property string swName
    required property color swColor
    property int itemIndex: -1
    property var itemRepeater
    readonly property bool keyboardTarget: true
    signal activated()
    activeFocusOnTab: true
    width: Style.space(30)
    height: Style.space(30)
    radius: width / 2
    color: swBtn.swColor
    border.width: root.pAccent === swBtn.swName && root.pAccentCustom.length === 0 ? 3 : 1
    border.color: root.pAccent === swBtn.swName && root.pAccentCustom.length === 0
      ? Color.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.3)
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        root.close()
        event.accepted = true
      } else if ([Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right].indexOf(event.key) >= 0) {
        root.moveGridFocus(swBtn, itemRepeater, itemIndex, 9, root.swatches.length, event.key)
        event.accepted = true
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
        swBtn.activated()
        event.accepted = true
      }
    }
    Rectangle {
      anchors.fill: parent
      radius: width / 2
      color: "transparent"
      border.width: swBtn.activeFocus ? 3 : 0
      border.color: Color.accent
      z: 1
    }
    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: swBtn.activated()
    }
  }

  component ThumbButton: Rectangle {
    id: thBtn
    required property string filePath
    property bool selected: false
    property int itemIndex: -1
    property var itemRepeater
    readonly property bool keyboardTarget: true
    signal activated()
    activeFocusOnTab: true
    width: 104
    height: 64
    radius: Style.space(8)
    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
    border.width: thBtn.selected ? 2 : 1
    border.color: thBtn.selected ? Color.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
    clip: true
    Keys.onPressed: function(event) {
      if (event.key === Qt.Key_Escape) {
        root.close()
        event.accepted = true
      } else if ([Qt.Key_Up, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right].indexOf(event.key) >= 0) {
        root.moveGridFocus(thBtn, itemRepeater, itemIndex, 4, root.wallpapers.length, event.key)
        event.accepted = true
      } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
        thBtn.activated()
        event.accepted = true
      }
    }
    Rectangle {
      anchors.fill: parent
      radius: parent.radius
      color: "transparent"
      border.width: thBtn.activeFocus ? 2 : 0
      border.color: Color.accent
      z: 1
    }
    Image {
      anchors.fill: parent
      source: Util.fileUrl(thBtn.filePath)
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
    }
    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: thBtn.activated()
    }
  }

  component BarMock: Item {
    id: barMock
    width: parent ? parent.width : 0
    height: 84
    Rectangle {
      anchors.fill: parent
      radius: Style.space(8)
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.06)
    }
    Rectangle {
      id: mockBar
      height: 22
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: root.pBar === "orbital.floating-bar" ? 18 : 0
      anchors.rightMargin: root.pBar === "orbital.floating-bar" ? 18 : 0
      anchors.top: root.pBarPos === "top" ? parent.top : undefined
      anchors.bottom: root.pBarPos === "bottom" ? parent.bottom : undefined
      color: Color.accent
      opacity: root.pTransparent ? 0.35 : 0.85
      radius: 6
      Row {
        anchors.fill: parent
        anchors.margins: 4
        spacing: 4
        Rectangle { width: 26; height: 14; radius: 3; color: Qt.rgba(255, 255, 255, 0.85) }
        Rectangle { width: 14; height: 14; radius: 3; color: Qt.rgba(255, 255, 255, 0.6) }
        Rectangle { width: 14; height: 14; radius: 3; color: Qt.rgba(255, 255, 255, 0.6) }
        Item { width: 8; height: 14 }
        Rectangle {
          width: 30; height: 14; radius: 3
          color: Qt.rgba(255, 255, 255, 0.75)
          visible: root.pDivider
        }
        Rectangle { width: 20; height: 14; radius: 3; color: Qt.rgba(255, 255, 255, 0.6) }
      }
    }
    Text {
      anchors.top: mockBar.bottom
      anchors.topMargin: 2
      anchors.horizontalCenter: parent.horizontalCenter
      text: (root.pBar === "orbital.floating-bar" ? "floating" : "full width")
        + " · " + root.pBarPos + (root.pTransparent ? " · transparent" : " · solid")
      textFormat: Text.PlainText
      color: root.foreground
      opacity: 0.55
      font.family: root.fontFamily
      font.pixelSize: Math.max(7, Style.font.bodySmall - 3)
    }
  }

  PanelWindow {
    id: panel
    visible: root.opened
    onVisibleChanged: if (visible) Qt.callLater(function() { root.focusSection(root.sectionIndex) })
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "orbital-settings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    MouseArea { anchors.fill: parent; onClicked: root.close() }

    Item {
      anchors.fill: parent
      focus: true
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) { root.close(); event.accepted = true }
      }
    }

    BorderSurface {
      id: card
      width: Style.space(720)
      height: Style.space(520)
      radius: root.cornerRadius
      anchors.centerIn: parent
      color: root.background
      borderSpec: root.borderSpec
      padding: Style.spacing.panelPadding

      // Absorb non-interactive clicks on the card (gaps, disabled rows, empty Flickable areas)
      // so they do not fall through to the backdrop MouseArea and close the panel.
      MouseArea { anchors.fill: parent; onClicked: {} }

      Column {
        id: mainCol
        anchors.fill: parent
        anchors.margins: Style.space(16)
        spacing: Style.space(10)

        Text {
          id: headerText
          text: "Orbital Settings"
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.title
          font.bold: true
        }

        Row {
          id: contentRow
          width: parent.width
          height: parent.height - headerText.height - footerRow.height - mainCol.spacing * 2
          spacing: Style.space(12)

          Column {
            id: sidebar
            width: Style.space(190)
            height: parent.height
            spacing: Style.space(2)
            enabled: root.settingsLoaded && !applyProc.running && !changeProc.running
            Repeater {
              id: sectionRows
              model: root.sections
              SideRow {
                required property var modelData
                required property int index
                label: modelData.label
                iconName: modelData.icon
                rowIdx: index
                onActivated: root.focusSection(index)
              }
            }
          }

          Rectangle {
            width: 1
            height: parent.height
            color: root.foreground
            opacity: 0.12
          }

          Item {
            id: contentArea
            width: parent.width - sidebar.width - 1 - parent.spacing * 2
            height: parent.height
            enabled: root.settingsLoaded && !applyProc.running && !changeProc.running
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                root.close()
                event.accepted = true
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 0
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Accent color (applies live)" }
                Grid {
                  columns: 9
                  columnSpacing: Style.space(8)
                  rowSpacing: Style.space(8)
                  Repeater {
                    id: swatchRepeater
                    model: root.swatches
                    SwatchButton {
                      required property var modelData
                      required property int index
                      swName: modelData.name
                      swColor: modelData.color
                      itemIndex: index
                      itemRepeater: swatchRepeater
                      onActivated: root.applyAccentLive(swName)
                    }
                  }
                }
                Row {
                  spacing: Style.space(8)
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Custom #"
                    textFormat: Text.PlainText
                    color: root.foreground
                    opacity: 0.6
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                  }
                  Rectangle {
                    width: 110
                    height: Style.space(30)
                    radius: Style.space(8)
                    anchors.verticalCenter: parent.verticalCenter
                    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
                    border.width: 1
                    border.color: hexInput.activeFocus ? Color.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
                    TextInput {
                      id: hexInput
                      readonly property bool keyboardTarget: true
                      anchors.fill: parent
                      anchors.leftMargin: 8
                      text: root.pAccentCustom
                      verticalAlignment: TextInput.AlignVCenter
                      maximumLength: 6
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      color: root.foreground
                      activeFocusOnTab: true
                      selectByMouse: true
                      Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                          root.moveKeyboardFocus(hexInput, event.key === Qt.Key_Down)
                          event.accepted = true
                        }
                      }
                      onEditingFinished: root.applyCustomHex(text)
                    }
                  }
                }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 1
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Bar" }
                BarMock {}
                OptionRow {
                  label: "orbital.floating-bar"
                  sub: "Floating, the theme default"
                  selected: root.pBar === "orbital.floating-bar"
                  onActivated: root.setPreference("bar", "orbital.floating-bar")
                }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 2
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Bar position" }
                BarMock {}
                OptionRow { label: "Bottom"; selected: root.pBarPos === "bottom"; onActivated: root.setPreference("bar-position", "bottom") }
                OptionRow { label: "Top"; selected: root.pBarPos === "top"; onActivated: root.setPreference("bar-position", "top") }
                OptionRow { label: "Left"; selected: root.pBarPos === "left"; onActivated: root.setPreference("bar-position", "left") }
                OptionRow { label: "Right"; selected: root.pBarPos === "right"; onActivated: root.setPreference("bar-position", "right") }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 3
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Widgets" }
                OptionRow {
                  label: root.pLock ? "Widgets locked" : "Widgets unlocked"
                  sub: "Locks bar rearranging (applies live)"
                  isSwitch: true
                  switchOn: root.pLock
                  onActivated: root.setPreference("widget-lock", root.pLock ? "false" : "true")
                }
                OptionRow {
                  label: "Divider on the bar"
                  sub: "Hairline between keyboard and clock"
                  isSwitch: true
                  switchOn: root.pDivider
                  onActivated: root.setPreference("divider", root.pDivider ? "false" : "true")
                }
                SectionTitle { label: root.tr("Workspaces widget") }
                OptionRow {
                  label: root.tr("Orbital Workspaces")
                  sub: root.tr("Built-in default")
                  selected: root.pWorkspaceProvider === "orbital.workspaces"
                  onActivated: if (root.pWorkspaceProvider !== "orbital.workspaces") root.setPreference("workspace-provider", "orbital.workspaces")
                }
                OptionRow {
                  enabled: root.pSpacesInstalled
                  label: root.tr("Omarchy Spaces (third-party)")
                  sub: root.pSpacesInstalled
                    ? root.tr("Optional external addon (tornikegomareli.spaces)")
                    : root.tr("Not installed — install externally with the command below")
                  selected: root.pWorkspaceProvider === "tornikegomareli.spaces"
                  onActivated: if (root.pSpacesInstalled && root.pWorkspaceProvider !== "tornikegomareli.spaces") root.setPreference("workspace-provider", "tornikegomareli.spaces")
                }
                Rectangle {
                  visible: !root.pSpacesInstalled
                  width: parent.width
                  height: Math.max(Style.space(62), noticeCol.implicitHeight + Style.space(16))
                  radius: Style.space(8)
                  color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.06)
                  border.width: 1
                  border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.16)
                  Row {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(8)
                    Column {
                      id: noticeCol
                      width: parent.width - copySpacesBtn.width - parent.spacing
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(2)
                      Text {
                        width: parent.width
                        text: root.tr("External third-party plugin (not bundled):")
                        textFormat: Text.PlainText
                        color: root.foreground
                        opacity: 0.75
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(7, Style.font.bodySmall - 2)
                        elide: Text.ElideRight
                      }
                      TextEdit {
                        width: parent.width
                        text: root.spacesInstallCmd
                        readOnly: true
                        selectByMouse: true
                        color: Color.accent
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(7, Style.font.bodySmall - 3)
                        wrapMode: TextEdit.WrapAnywhere
                      }
                    }
                    Rectangle {
                      id: copySpacesBtn
                      readonly property bool keyboardTarget: true
                      activeFocusOnTab: true
                      width: Style.space(66)
                      height: Style.space(28)
                      radius: Style.space(6)
                      anchors.verticalCenter: parent.verticalCenter
                      color: copySpacesMouse.containsMouse
                        ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.22)
                        : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.1)
                      border.width: copySpacesBtn.activeFocus ? 2 : 1
                      border.color: copySpacesBtn.activeFocus ? Color.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
                      Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Escape) {
                          root.close()
                          event.accepted = true
                        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                          root.moveKeyboardFocus(copySpacesBtn, event.key === Qt.Key_Down)
                          event.accepted = true
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                          root.copySpacesCommand()
                          event.accepted = true
                        }
                      }
                      Text {
                        anchors.centerIn: parent
                        text: root.tr("Copy")
                        textFormat: Text.PlainText
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(7, Style.font.bodySmall - 2)
                      }
                      MouseArea {
                        id: copySpacesMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.copySpacesCommand()
                      }
                    }
                  }
                }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 4
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Keyboard" }
                OptionRow { label: "us"; sub: "US only"; selected: root.pKeyboard === "us"; onActivated: root.setPreference("keyboard", "us") }
                OptionRow { label: "us,br"; sub: "US default; Alt+Shift switches"; selected: root.pKeyboard === "us,br"; onActivated: root.setPreference("keyboard", "us,br") }
                OptionRow { label: "br,us"; sub: "BR default; Alt+Shift switches"; selected: root.pKeyboard === "br,us"; onActivated: root.setPreference("keyboard", "br,us") }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 5
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Wallpaper" }
                OptionRow {
                  label: "Keep current"
                  selected: root.pWallpaper.length === 0
                  onActivated: root.setPreference("wallpaper", "")
                }
                Grid {
                  columns: 4
                  columnSpacing: Style.space(8)
                  rowSpacing: Style.space(8)
                  Repeater {
                    id: wallpaperRepeater
                    model: root.wallpapers
                    ThumbButton {
                      required property var modelData
                      required property int index
                      filePath: String(modelData)
                      itemIndex: index
                      itemRepeater: wallpaperRepeater
                      selected: root.pWallpaper === String(modelData)
                      onActivated: root.setPreference("wallpaper", String(modelData))
                    }
                  }
                }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 6
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Avatar" }
                OptionRow { label: "Keep"; selected: root.pAvatarMode === "keep"; onActivated: root.setPreference("avatar", "keep") }
                OptionRow { label: "GitHub photo"; sub: "Needs gh auth login"; selected: root.pAvatarMode === "github"; onActivated: root.setPreference("avatar", "github") }
                OptionRow { label: "Remove avatar"; selected: root.pAvatarMode === "clear"; onActivated: root.setPreference("avatar", "clear") }
                OptionRow { label: "File..."; sub: root.pAvatarPath.length > 0 ? root.pAvatarPath : "Image path"; selected: root.pAvatarMode === "file"; onActivated: { root.pAvatarMode = "file"; avatarPathInput.forceActiveFocus() } }
                Rectangle {
                  visible: root.pAvatarMode === "file"
                  width: parent.width
                  height: Style.space(30)
                  radius: Style.space(8)
                  color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.08)
                  border.width: 1
                  border.color: avatarPathInput.activeFocus ? Color.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
                  TextInput {
                    id: avatarPathInput
                    readonly property bool keyboardTarget: true
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    text: root.pAvatarPath
                    verticalAlignment: TextInput.AlignVCenter
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                    color: root.foreground
                    activeFocusOnTab: true
                    selectByMouse: true
                    onTextChanged: root.pAvatarPath = text
                    onEditingFinished: {
                      if (text.length > 0) root.setPreference("avatar", "file:" + text)
                    }
                  }
                }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 7
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Bar transparency" }
                BarMock {}
                OptionRow {
                  label: "Transparent bar"
                  isSwitch: true
                  switchOn: root.pTransparent
                  onActivated: root.setPreference("transparency", root.pTransparent ? "false" : "true")
                }
              }
            }

            Item {
              anchors.fill: parent
              visible: root.sectionIndex === 8
              Column {
                anchors.fill: parent
                spacing: Style.space(8)
                SectionTitle { label: "Window gaps" }
                OptionRow { label: "Default"; sub: "8/12, the author's"; selected: root.pGaps === "8,12"; onActivated: root.setPreference("gaps", "8,12") }
                OptionRow { label: "Compact"; sub: "4/4"; selected: root.pGaps === "4,4"; onActivated: root.setPreference("gaps", "4,4") }
                OptionRow { label: "No gaps"; sub: "0, all tiled"; selected: root.pGaps === "0,0"; onActivated: root.setPreference("gaps", "0,0") }
              }
            }

            Flickable {
              anchors.fill: parent
              visible: root.sectionIndex === 9
              clip: true
              contentWidth: width
              contentHeight: extrasCol.implicitHeight
              Column {
                id: extrasCol
                width: parent.width
                spacing: Style.space(8)
                SectionTitle { label: "Extras" }
                SectionTitle { label: "Keyboard shortcut style" }
                OptionRow { label: "Default"; sub: "Keep Omarchy shortcuts"; selected: root.pShortcutStyle === "default"; onActivated: root.setPreference("shortcuts", "default") }
                OptionRow { label: "Mac-style"; sub: "⌘ uses Super; ⌥ uses Alt; app shortcuts use Ctrl"; selected: root.pShortcutStyle === "mac"; onActivated: root.setPreference("shortcuts", "mac") }
                OptionRow { label: "Windows-style"; sub: "Super+R, Super+E and friends"; selected: root.pShortcutStyle === "windows"; onActivated: root.setPreference("shortcuts", "windows") }
                SectionTitle { label: root.tr("Workspace overview (Hyprtasking)") }
                OptionRow {
                  enabled: root.pOverviewInstalled
                  isSwitch: true
                  switchOn: root.pOverviewEnabled
                  label: root.tr("Workspace overview")
                  sub: root.pOverviewInstalled
                    ? root.tr("Optional external Hyprtasking plugin")
                    : root.tr("Not installed — build externally with the command below")
                  onActivated: if (root.pOverviewInstalled) root.setPreference("overview", root.pOverviewEnabled ? "false" : "true")
                }
                Rectangle {
                  visible: !root.pOverviewInstalled
                  width: parent.width
                  height: Math.max(Style.space(62), overviewNoticeCol.implicitHeight + Style.space(16))
                  radius: Style.space(8)
                  color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.06)
                  border.width: 1
                  border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.16)
                  Row {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    spacing: Style.space(8)
                    Column {
                      id: overviewNoticeCol
                      width: parent.width - copyOverviewBtn.width - parent.spacing
                      anchors.verticalCenter: parent.verticalCenter
                      spacing: Style.space(2)
                      Text {
                        width: parent.width
                        text: root.tr("External Hyprland plugin (not bundled):")
                        textFormat: Text.PlainText
                        color: root.foreground
                        opacity: 0.75
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(7, Style.font.bodySmall - 2)
                        elide: Text.ElideRight
                      }
                      TextEdit {
                        width: parent.width
                        text: root.overviewInstallCmd
                        readOnly: true
                        selectByMouse: true
                        color: Color.accent
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(7, Style.font.bodySmall - 3)
                        wrapMode: TextEdit.WrapAnywhere
                      }
                    }
                    Rectangle {
                      id: copyOverviewBtn
                      readonly property bool keyboardTarget: true
                      activeFocusOnTab: true
                      width: Style.space(66)
                      height: Style.space(28)
                      radius: Style.space(6)
                      anchors.verticalCenter: parent.verticalCenter
                      color: copyOverviewMouse.containsMouse
                        ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.22)
                        : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.1)
                      border.width: copyOverviewBtn.activeFocus ? 2 : 1
                      border.color: copyOverviewBtn.activeFocus ? Color.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.25)
                      Keys.onPressed: function(event) {
                        if (event.key === Qt.Key_Escape) {
                          root.close()
                          event.accepted = true
                        } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
                          root.moveKeyboardFocus(copyOverviewBtn, event.key === Qt.Key_Down)
                          event.accepted = true
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                          root.copyOverviewCommand()
                          event.accepted = true
                        }
                      }
                      Text {
                        anchors.centerIn: parent
                        text: root.tr("Copy")
                        textFormat: Text.PlainText
                        color: root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Math.max(7, Style.font.bodySmall - 2)
                      }
                      MouseArea {
                        id: copyOverviewMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.copyOverviewCommand()
                      }
                    }
                  }
                }
                SectionTitle { visible: root.pOverviewInstalled; label: root.tr("Overview layout") }
                OptionRow {
                  visible: root.pOverviewInstalled
                  enabled: root.pOverviewInstalled
                  label: root.tr("Auto (adaptive)")
                  sub: root.tr("Linear when <=4 occupied workspaces, Grid otherwise")
                  selected: root.pOverviewLayout === "auto"
                  onActivated: root.setPreference("overview-layout", "auto")
                }
                OptionRow {
                  visible: root.pOverviewInstalled
                  enabled: root.pOverviewInstalled
                  label: root.tr("Grid")
                  sub: root.tr("3x3 grid overview")
                  selected: root.pOverviewLayout === "grid"
                  onActivated: root.setPreference("overview-layout", "grid")
                }
                OptionRow {
                  visible: root.pOverviewInstalled
                  enabled: root.pOverviewInstalled
                  label: root.tr("Linear")
                  sub: root.tr("Horizontal workspace strip")
                  selected: root.pOverviewLayout === "linear"
                  onActivated: root.setPreference("overview-layout", "linear")
                }
                SectionTitle { visible: root.pOverviewInstalled; label: root.tr("Overview hotkey") }
                OptionRow {
                  visible: root.pOverviewInstalled
                  enabled: root.pOverviewInstalled
                  label: "SUPER + TAB"
                  sub: root.tr("Default overview shortcut")
                  selected: root.pOverviewHotkey === "SUPER + TAB"
                  onActivated: root.setPreference("overview-hotkey", "SUPER + TAB")
                }
                OptionRow {
                  visible: root.pOverviewInstalled
                  enabled: root.pOverviewInstalled
                  label: "SUPER + GRAVE"
                  sub: root.tr("Alternative shortcut (avoids Super+Tab conflict)")
                  selected: root.pOverviewHotkey === "SUPER + GRAVE"
                  onActivated: root.setPreference("overview-hotkey", "SUPER + GRAVE")
                }
                OptionRow {
                  visible: root.pOverviewInstalled
                  enabled: root.pOverviewInstalled
                  label: "SUPER + O"
                  sub: root.tr("Dedicated overview shortcut")
                  selected: root.pOverviewHotkey === "SUPER + O"
                  onActivated: root.setPreference("overview-hotkey", "SUPER + O")
                }
                OptionRow {
                  visible: root.pOverviewInstalled
                  enabled: root.pOverviewInstalled
                  label: "SUPER + W"
                  sub: root.tr("Window/overview shortcut")
                  selected: root.pOverviewHotkey === "SUPER + W"
                  onActivated: root.setPreference("overview-hotkey", "SUPER + W")
                }
                Rectangle {
                  visible: root.pOverviewInstalled && (root.pMacosPreset || root.pShortcutStyle === "mac") && root.pOverviewHotkey === "SUPER + TAB"
                  width: parent.width
                  height: Math.max(Style.space(42), macosWarnText.implicitHeight + Style.space(12))
                  radius: Style.space(8)
                  color: Qt.rgba(1, 0.72, 0.25, 0.14)
                  border.width: 1
                  border.color: Qt.rgba(1, 0.72, 0.25, 0.45)
                  Text {
                    id: macosWarnText
                    anchors.fill: parent
                    anchors.margins: Style.space(8)
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.WordWrap
                    text: root.tr("Mac-style / macos-like preset uses Super+Tab for Cmd+Tab; choose another hotkey such as Super+Grave to avoid conflict.")
                    textFormat: Text.PlainText
                    color: root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Math.max(7, Style.font.bodySmall - 2)
                  }
                }
                OptionRow {
                  label: "Reset dock pins"
                  sub: "Asks first; your pins are backed up"
                  selected: root.pResetPins
                  onActivated: { if (root.settingsLoaded) root.confirmResetPins = true }
                }
                OptionRow {
                  label: "Restore dock pins"
                  sub: "Bring back the pins saved before the last reset"
                  visible: root.pPinsBackup
                  selected: false
                  onActivated: root.setPreference("restore-pins", "true")
                }
              }
            }
          }
        }

        Row {
          id: footerRow
          width: parent.width
          spacing: Style.space(10)
          Text {
            width: parent.width - applyButton.width - closeButton.width - parent.spacing * 2
            anchors.verticalCenter: parent.verticalCenter
            text: root.statusText
            textFormat: Text.PlainText
            color: root.foreground
            opacity: 0.7
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }
          Rectangle {
            id: closeButton
            readonly property bool keyboardTarget: true
            activeFocusOnTab: true
            width: 90
            height: Style.space(34)
            radius: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            color: closeMouse.containsMouse
              ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12) : "transparent"
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                root.close()
                event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.close()
                event.accepted = true
              }
            }
            Rectangle {
              anchors.fill: parent
              radius: parent.radius
              color: "transparent"
              border.width: closeButton.activeFocus ? 2 : 0
              border.color: Color.accent
            }
            border.width: 1
            border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.3)
            Text {
              anchors.centerIn: parent
              text: "Close"
              textFormat: Text.PlainText
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
            }
            MouseArea {
              id: closeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.close()
            }
          }
          Rectangle {
          id: applyButton
            readonly property bool keyboardTarget: true
            activeFocusOnTab: true
            width: 170
            height: Style.space(34)
            radius: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            color: Color.accent
            Keys.onPressed: function(event) {
              if (event.key === Qt.Key_Escape) {
                root.close()
                event.accepted = true
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
                root.reloadHyprland()
                event.accepted = true
              }
            }
            Rectangle {
              anchors.fill: parent
              radius: parent.radius
              color: "transparent"
              border.width: applyButton.activeFocus ? 2 : 0
              border.color: root.foreground
            }
            opacity: root.settingsLoaded && !applyProc.running && !changeProc.running && root.changeQueue.length === 0 ? 1 : 0.45
            Text {
              anchors.centerIn: parent
              text: "Reload Hyprland"
              textFormat: Text.PlainText
              color: Color.background
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
            }
            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              enabled: root.settingsLoaded && !applyProc.running && !changeProc.running && root.changeQueue.length === 0
              onClicked: root.reloadHyprland()
            }
          }
        }
      }
    }
  }
}
