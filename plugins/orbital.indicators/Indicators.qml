import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "IndicatorsModel.js" as Model

// System state switches (screen recording, night light, ...). The ones that are
// on stay in the bar; all of them, on or off, are listed in a card that pops out
// of the trigger button. Nothing appears, grows or slides over the bar on hover.
BarWidget {
  id: root
  moduleName: "orbital.indicators"

  // Contract with the indicator files (BarIndicator and the indicators built on
  // it): they listen for refreshRequested, call refresh() on the host and read
  // revealInactiveIndicators. Inactive indicators are never revealed in the bar.
  readonly property bool revealInactiveIndicators: false
  signal refreshRequested()

  property bool popupOpen: false
  property string focusId: ""
  property string hoverId: ""
  property bool keyboardActive: false
  // The row whose Copy button was just pressed ("Copied" for a moment).
  property string copiedId: ""

  // What each live indicator reports, by id, and the live items themselves (a
  // row click presses the very item that drives the bar, so no indicator and no
  // process it spawns exists twice).
  property var indicatorStates: ({})
  property var indicatorItems: ({})

  // What only the card knows. Failures stay until dismissed, retried or the live
  // state changes; a switch waits for the live state to confirm it; the one-step
  // "start the service" button has a confirm and a running phase.
  property var rowErrors: ({})
  property var pendingInfo: ({})
  property var setupPhases: ({})
  property var errorsSeen: ({})
  property real nowMs: 0
  // The row items on screen, by id, to scroll the focused one into view.
  property var rowItems: ({})

  readonly property var entries: Model.entriesFromSettings(settings)
  readonly property var pendingView: {
    var view = {}
    for (var id in pendingInfo) view[id] = { expected: pendingInfo[id].expected, elapsed: nowMs - pendingInfo[id].startedAt }
    return view
  }
  readonly property var rows: Model.buildRows(entries, indicatorStates, { errors: rowErrors, pending: pendingView, setup: setupPhases })
  readonly property var rowMap: Model.rowMap(rows)
  readonly property int rowCount: rows.length
  readonly property int activeCount: Model.activeCount(rows)
  readonly property var summary: Model.summary(rows)

  // Which section each row sits in is fixed when the card opens (and when a row
  // stops being "Checking…"), so switching a row never slides its neighbour under
  // the pointer. `layout` only changes when the sections really change, so the row
  // items keep their identity while their data updates.
  property var snapshot: null
  readonly property var liveSections: Model.displaySections(rows, snapshot)
  property var layout: []
  property string layoutKey: ""
  readonly property var orderedIds: Model.sectionIds(layout)

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property bool fixedAtStart: fixedEdge === "start"

  // Card geometry. Every size comes from the tokens (theme-scaled, with floors).
  // The height follows the content and is capped by the screen; only the list
  // scrolls, never the header.
  readonly property int cardWidth: cardTokens.cardWidth
  readonly property int headerHeight: cardTokens.headerHeight
  readonly property real listContentHeight: listColumn.implicitHeight
  readonly property real listRoom: popup.availableCardHeight > 0
    ? Math.max(0, popup.availableCardHeight - popup.verticalContentInset - headerHeight - cardTokens.sp2)
    : listContentHeight
  readonly property int listHeight: Math.ceil(Math.min(listContentHeight, listRoom))
  readonly property bool listScrolls: listContentHeight > listHeight

  readonly property Item triggerItem: triggerButton

  // Read-only handles for the test harness and screenshots: the card's content
  // item and its window size.
  readonly property Item cardContent: keys
  readonly property real cardImplicitWidth: popup.implicitWidth
  readonly property real cardImplicitHeight: popup.implicitHeight

  PopupTokens {
    id: cardTokens
    fontFamily: root.fontFamily
  }

  // What the row delegates read (they are given the card as `host`).
  readonly property var tokens: cardTokens

  function refresh() { root.refreshRequested() }

  function setIndicatorState(id, state, item) {
    indicatorItems[id] = item
    var previous = indicatorStates[id]
    if (previous !== undefined && JSON.stringify(previous) === JSON.stringify(state)) return
    // The live state moved (a toggle confirmed, a recording stopped): any failure
    // shown for the row is out of date.
    if (previous !== undefined && previous.active !== state.active) clearError(id)
    var next = {}
    for (var key in indicatorStates) next[key] = indicatorStates[key]
    next[id] = state
    indicatorStates = next
  }

  // An indicator's own `lastError` becomes the row's failure, once per message.
  function noteIndicatorError(id, message) {
    var text = String(message || "")
    if (text === "") {
      if (errorsSeen[id] !== undefined) delete errorsSeen[id]
      return
    }
    if (errorsSeen[id] === text) return
    errorsSeen[id] = text
    setError(id, text)
  }

  function setError(id, text) { rowErrors = withKey(rowErrors, id, String(text)) }
  function clearError(id) { if (rowErrors[id] !== undefined) rowErrors = withoutKey(rowErrors, id) }
  function dismissError(id) { clearError(id) }

  function withKey(source, key, value) {
    var copy = {}
    for (var name in source) copy[name] = source[name]
    copy[key] = value
    return copy
  }

  function withoutKey(source, key) {
    var copy = {}
    for (var name in source) if (name !== key) copy[name] = source[name]
    return copy
  }

  // ---------------------------------------------------------------- open and close
  function syncLayout() {
    var key = JSON.stringify(liveSections.map(function(section) { return [section.key, section.ids] }))
    if (key === layoutKey) return
    layoutKey = key
    layout = liveSections
  }

  onLiveSectionsChanged: syncLayout()

  onRowsChanged: {
    if (!popupOpen || !snapshot) return
    var next = Model.refreshSnapshot(snapshot, rows)
    if (next !== snapshot) snapshot = next
  }

  function openPopup() {
    if (popupOpen || rowCount === 0) return
    hoverId = ""
    focusId = ""
    keyboardActive = false
    snapshot = Model.snapshotGroups(rows)
    syncLayout()
    popupOpen = true
  }

  function closePopup() {
    popupOpen = false
    hoverId = ""
    focusId = ""
    keyboardActive = false
    snapshot = null
    resetSetupConfirm()
  }

  // PopupCard.close() lands here.
  function close() { closePopup() }

  function togglePopup() {
    if (popupOpen) closePopup()
    else openPopup()
  }

  // ------------------------------------------------------------ pointer and focus
  function pointerEntered(id) {
    keyboardActive = false
    hoverId = id
  }

  function pointerExited(id) {
    if (hoverId === id) hoverId = ""
  }

  function rowClicked(id) {
    keyboardActive = false
    focusId = id
    activateRow(id)
  }

  function focusRow(id) {
    keyboardActive = true
    hoverId = ""
    focusId = id
    if (id !== "") scrollToRow(id)
  }

  onFocusIdChanged: resetSetupConfirm(focusId)

  function scrollToRow(id) {
    var item = rowItems[id]
    if (!item) return
    var top = item.mapToItem(listColumn, 0, 0).y
    listFlick.contentY = Model.scrollOffsetForRect(listFlick.contentY, listFlick.height, top, item.height)
  }

  // ------------------------------------------------------------------- activating
  // Clicking a row does what clicking the indicator in the bar does: the live
  // item's own press handler runs. A switch also waits for the live state to
  // confirm it (see tickPending); a row that is unavailable fixes or explains itself
  // instead.
  function activateRow(id) {
    var row = rowMap[id]
    if (!row || !row.actionable || row.busy) return
    clearError(id)
    if (!row.available) {
      if (row.hasSetup) beginSetup(id)
      else if (row.hint !== "") copyHint(id)
      return
    }
    var item = indicatorItems[id]
    if (!item) return
    if (row.kind === Model.KIND_SWITCH && !row.closesPopup) startPending(id, !row.active)
    item.pressed(Qt.LeftButton)
    if (row.closesPopup) closePopup()
  }

  function retryRow(id) {
    var row = rowMap[id]
    clearError(id)
    if (row && !row.available && row.hasSetup) runSetup(id)
    else activateRow(id)
  }

  function startPending(id, expected) {
    nowMs = Date.now()
    pendingInfo = withKey(pendingInfo, id, { expected: expected, startedAt: nowMs })
  }

  // Compares each pending switch with the live state: confirmed, still waiting
  // (the spinner shows from 150 ms), or failed after 3 s (the button goes back to
  // where it was and the row says why).
  function tickPending() {
    nowMs = Date.now()
    var next = pendingInfo
    for (var id in pendingInfo) {
      var info = pendingInfo[id]
      var row = rowMap[id]
      var verdict = Model.settle(info.expected, row ? row.active : info.expected, nowMs - info.startedAt)
      if (verdict === "pending") continue
      next = withoutKey(next, id)
      if (verdict === "failed") setError(id, Model.failureText(id, info.expected))
    }
    if (next !== pendingInfo) pendingInfo = next
  }

  Timer {
    id: pendingTimer
    interval: 50
    repeat: true
    running: Object.keys(root.pendingInfo).length > 0
    onTriggered: root.tickPending()
  }

  // ------------------------------------------------------------------- copy command
  function copyHint(id) {
    var row = rowMap[id]
    if (!row || row.hint === "") return
    Quickshell.execDetached(["wl-copy", row.hint])
    copiedId = id
    copiedTimer.restart()
  }

  Timer {
    id: copiedTimer
    interval: cardTokens.copiedMs
    onTriggered: root.copiedId = ""
  }

  // ------------------------------------------------------- one-step "start service"
  // First press asks for confirmation inline, the second runs the command (kept in
  // the model, never here). It is a user service: no sudo.
  readonly property int setupConfirmMs: 6000
  readonly property int setupVerifyMs: 1000
  readonly property int setupVerifyTries: 6
  property string setupId: ""
  property int setupTries: 0

  function setPhase(id, phase) {
    setupPhases = phase === "" ? withoutKey(setupPhases, id) : withKey(setupPhases, id, phase)
  }

  function beginSetup(id) {
    var phase = setupPhases[id] || ""
    if (phase === "running") return
    if (phase === "confirm") {
      runSetup(id)
      return
    }
    setPhase(id, "confirm")
    confirmTimer.restart()
  }

  // Leaves the confirmation of every row but `keep` (focus moved, card closed, time passed).
  function resetSetupConfirm(keep) {
    for (var id in setupPhases) {
      if (id !== keep && setupPhases[id] === "confirm") setPhase(id, "")
    }
  }

  Timer {
    id: confirmTimer
    interval: root.setupConfirmMs
    onTriggered: root.resetSetupConfirm("")
  }

  function runSetup(id) {
    var definition = Model.definitionFor(id)
    if (!definition || !definition.setup || setupProc.running) return
    confirmTimer.stop()
    setupId = id
    setPhase(id, "running")
    setupProc.command = definition.setup.command
    setupProc.running = true
  }

  function finishSetup(exitCode, detail) {
    var id = setupId
    if (id === "") return
    if (exitCode !== 0) {
      setPhase(id, "")
      setError(id, Model.setupFailureText(id, detail))
      setupId = ""
      return
    }
    // The service is starting: ask the indicators to look again until it answers.
    setupTries = 0
    root.refresh()
    verifyTimer.restart()
  }

  function verifySetup() {
    var id = setupId
    var row = rowMap[id]
    if (!row || row.available) {
      setPhase(id, "")
      setupId = ""
      verifyTimer.stop()
      return
    }
    setupTries += 1
    if (setupTries >= setupVerifyTries) {
      verifyTimer.stop()
      setPhase(id, "")
      setError(id, Model.setupFailureText(id, "It isn’t answering yet."))
      setupId = ""
      return
    }
    root.refresh()
  }

  Timer {
    id: verifyTimer
    interval: root.setupVerifyMs
    repeat: true
    onTriggered: root.verifySetup()
  }

  Timer {
    id: setupExitTimer
    interval: 100
    property int code: 0
    onTriggered: root.finishSetup(code, setupError.text)
  }

  Process {
    id: setupProc
    stderr: StdioCollector {
      id: setupError
      waitForEnd: true
    }
    // Let the last of the error text arrive before reading it.
    onExited: function(exitCode) {
      setupExitTimer.code = exitCode
      setupExitTimer.restart()
    }
  }

  // ---------------------------------------------------------------------- keyboard
  // Keyboard handling for the card. Returns true when the key was ours.
  function handleKey(event) {
    switch (event.key) {
    case Qt.Key_Escape: closePopup(); return true
    case Qt.Key_Up: focusRow(Model.nextFocus(orderedIds, focusId, "up")); return true
    case Qt.Key_Down: focusRow(Model.nextFocus(orderedIds, focusId, "down")); return true
    case Qt.Key_Home: focusRow(Model.nextFocus(orderedIds, focusId, "home")); return true
    case Qt.Key_End: focusRow(Model.nextFocus(orderedIds, focusId, "end")); return true
    case Qt.Key_Tab:
    case Qt.Key_Backtab: {
      var backwards = event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)
      focusRow(Model.nextFocus(orderedIds, focusId, backwards ? "backtab" : "tab"))
      return true
    }
    case Qt.Key_Return:
    case Qt.Key_Enter:
    case Qt.Key_Space: {
      var row = rowMap[focusId]
      if (!row) return true
      if (row.error !== "") retryRow(focusId)
      else activateRow(focusId)
      return true
    }
    case Qt.Key_Delete:
    case Qt.Key_Backspace: {
      var current = rowMap[focusId]
      if (!current) return true
      if (current.error !== "") dismissError(focusId)
      else if (current.setupPhase === "confirm") setPhase(focusId, "")
      return true
    }
    case Qt.Key_C: {
      var target = rowMap[focusId]
      if (target && !target.available && target.hint !== "") copyHint(focusId)
      return true
    }
    default: return false
    }
  }

  // One instance of every indicator exists, whether or not its row is showing,
  // because each reads its own state. The model is only rebuilt when the
  // configured list really changes.
  ListModel { id: entryModel }
  property string entryKey: ""

  function syncEntryModel() {
    var key = JSON.stringify(entries)
    if (key === entryKey) return
    entryKey = key
    entryModel.clear()
    for (var i = 0; i < entries.length; i++) entryModel.append({ entryJson: JSON.stringify(entries[i]) })
  }

  onEntriesChanged: syncEntryModel()
  onPopupOpenChanged: if (popupOpen && root.bar) root.bar.hideTooltip(triggerButton)

  Component.onCompleted: {
    syncEntryModel()
    root.refreshRequested()
  }


  // The refresh target is the one the system scripts already call
  // (omarchy-sudo-passwordless, omarchy-reminder, omarchy-capture-screenrecording,
  // ...). The built-in widget is not loaded while this one replaces it, so the
  // target is free; as with several bars, the first live handler answers and
  // broadcast() relays the call to every instance.
  ShellIpc {
    target: "omarchy.indicators"

    function refresh(): void { root.broadcast("refresh") }
  }

  ShellIpc {
    target: "orbital.indicators"

    function refresh(): void { root.broadcast("refresh") }
    function open(): void { root.openPopup() }
    function close(): void { root.closePopup() }
    function toggle(): void { root.togglePopup() }
  }

  visible: rowCount > 0
  clip: false
  implicitWidth: root.vertical ? root.barSize : horizontalGeometry.implicitWidth
  implicitHeight: root.vertical ? verticalGeometry.implicitHeight : root.barSize

  // The trigger stays on the widget's fixed edge and active indicators grow on
  // the far side of it, so the buttons already showing keep their click targets.
  QtObject {
    id: horizontalGeometry
    readonly property real implicitWidth: triggerButton.implicitWidth + activeGrid.implicitWidth
  }

  QtObject {
    id: verticalGeometry
    readonly property real implicitHeight: triggerButton.implicitHeight + activeGrid.implicitHeight
  }

  BarIconButton {
    id: triggerButton
    bar: root.bar
    visible: root.rowCount > 0
    text: Model.TRIGGER_GLYPH
    tooltipText: root.popupOpen ? "" : Model.triggerTooltip(root.rows, false)
    x: root.vertical ? 0 : (root.fixedAtStart ? 0 : activeGrid.implicitWidth)
    y: root.vertical ? (root.fixedAtStart ? 0 : activeGrid.implicitHeight) : 0
    onPressed: function(button) {
      if (button === Qt.LeftButton) root.togglePopup()
    }
  }

  Grid {
    id: activeGrid
    x: root.vertical ? 0 : (root.fixedAtStart ? triggerButton.implicitWidth : 0)
    y: root.vertical ? (root.fixedAtStart ? triggerButton.implicitHeight : 0) : 0
    flow: root.vertical ? Grid.TopToBottom : Grid.LeftToRight
    rows: root.vertical ? 99 : 1
    columns: root.vertical ? 1 : 99
    spacing: 0

    Repeater {
      model: entryModel

      IndicatorSlot {
        required property string entryJson
        entry: JSON.parse(entryJson)
      }
    }
  }

  component IndicatorSlot: Item {
    id: slot

    required property var entry
    readonly property string indicatorId: Model.entryId(entry)
    readonly property var indicatorSettings: Model.entrySettings(entry)

    implicitWidth: source.item && source.item.visible ? source.item.implicitWidth : 0
    implicitHeight: source.item && source.item.visible ? source.item.implicitHeight : 0
    width: implicitWidth
    height: implicitHeight

    onIndicatorSettingsChanged: injectProps()

    Loader {
      id: source
      anchors.fill: parent
      source: slot.indicatorId ? Qt.resolvedUrl("indicators/" + slot.indicatorId + ".qml") : ""
      onLoaded: {
        slot.injectProps()
        slot.syncState()
      }
      onStatusChanged: if (status === Loader.Error) console.warn("Indicator loader error", slot.indicatorId, source)
    }

    // The bar shows only the indicators that are on; the rest are listed in the
    // popup. A tooltip would land on the open card, so none shows while it is up.
    Binding {
      target: source.item
      property: "tooltipText"
      value: ""
      when: root.popupOpen && !!source.item
    }

    Connections {
      target: source.item
      ignoreUnknownSignals: true
      function onActiveChanged() { slot.syncState() }
      function onTextChanged() { slot.syncState() }
      function onStatusDetailChanged() { slot.syncState() }
      function onReminderCountChanged() { slot.syncState() }
      function onKnownChanged() { slot.syncState() }
      function onAvailableChanged() { slot.syncState() }
      function onBusyChanged() { slot.syncState() }
      function onLastErrorChanged() { slot.syncErrors() }
    }

    function injectProps() {
      var target = source.item
      if (!target) return
      if ("bar" in target) target.bar = root.bar
      if ("moduleName" in target) target.moduleName = slot.indicatorId
      if ("settings" in target) target.settings = slot.indicatorSettings
      if ("indicatorBlock" in target) target.indicatorBlock = "active"
      if ("indicatorHost" in target) target.indicatorHost = root
    }

    // Optional contract with the card (every field may be absent): `known` (the
    // probe has answered), `available` (the thing it controls can work), `busy`
    // (something is in flight), `lastError` (why the last press failed), plus the
    // reminder count. Absent means known, available and idle.
    function syncState() {
      var target = source.item
      if (!target) return
      root.setIndicatorState(slot.indicatorId, {
        active: target.active === true,
        detail: "statusDetail" in target ? String(target.statusDetail || "") : "",
        icon: String(target.text || ""),
        count: "reminderCount" in target ? Number(target.reminderCount) || 0 : 0,
        known: "known" in target ? target.known === true : true,
        available: "available" in target ? target.available !== false : true,
        busy: "busy" in target ? target.busy === true : false
      }, target)
      slot.syncErrors()
    }

    function syncErrors() {
      var target = source.item
      if (!target || !("lastError" in target)) return
      root.noteIndicatorError(slot.indicatorId, String(target.lastError || ""))
    }

    Connections {
      target: root
      function onBarChanged() { slot.injectProps() }
    }
  }

  // The card: rises out of the bar above (or beside, on a vertical bar) the
  // trigger. PopupCard anchors it, keeps it on screen and dismisses it on an
  // outside click. Elevation is the theme's border plus a one-pixel inner
  // highlight (no drop shadow: the card is the window).
  PopupCard {
    id: popup
    anchorItem: root.triggerItem || root
    owner: root
    bar: root.bar
    open: root.popupOpen && root.rowCount > 0
    // As far from the bar as the bar floats from the screen edge.
    margin: Model.popupGap(root.bar ? root.bar.floatGap : 0, Style.gapsOut)
    padding: cardTokens.sp2

    readonly property int scrollGutter: root.listScrolls ? cardTokens.sp2 : 0

    contentWidth: popup.fittedContentWidth(root.cardWidth)
    contentHeight: popup.fittedContentHeight(root.headerHeight + cardTokens.sp2 + root.listHeight)

    // A Connections child would be assigned to PopupCard's default (visual
    // children) property and fail to load, so listen with a plain handler.
    onOpenChanged: {
      if (popup.open) Qt.callLater(function() { keys.forceActiveFocus() })
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onPressed: function(event) {
        if (root.handleKey(event)) event.accepted = true
      }

      Rectangle {
        x: Style.cornerRadius - popup.padding
        y: -popup.padding
        width: parent.width + 2 * (popup.padding - Style.cornerRadius)
        height: cardTokens.highlightHeight
        color: cardTokens.highlight
      }

      Column {
        anchors.fill: parent
        spacing: cardTokens.sp2

        Item {
          width: parent.width
          height: root.headerHeight

          Text {
            anchors.left: parent.left
            anchors.leftMargin: cardTokens.sp2
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Indicators"
            color: cardTokens.text
            font.family: cardTokens.fontFamily
            font.pixelSize: cardTokens.fontTitle
            font.bold: true
          }

          SummaryPill {
            anchors.right: parent.right
            anchors.rightMargin: cardTokens.sp2
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Flickable {
          id: listFlick
          width: parent.width
          height: root.listHeight
          contentWidth: width
          contentHeight: listColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: root.listScrolls

          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          Column {
            id: listColumn
            width: listFlick.width - popup.scrollGutter
            spacing: cardTokens.sp1

            Repeater {
              model: root.layout

              delegate: Column {
                id: sectionBox

                required property var modelData

                width: listColumn.width
                spacing: cardTokens.sp1

                SectionLabel {
                  width: parent.width
                  tokens: cardTokens
                  title: sectionBox.modelData.title
                  count: sectionBox.modelData.count
                }

                // Nothing on: say so, instead of an empty gap.
                Text {
                  visible: sectionBox.modelData.ids.length === 0
                  width: parent.width
                  leftPadding: cardTokens.sp2
                  rightPadding: cardTokens.sp2
                  bottomPadding: cardTokens.sp2
                  textFormat: Text.PlainText
                  text: sectionBox.modelData.emptyText
                  wrapMode: Text.Wrap
                  color: cardTokens.textSecondary
                  font.family: cardTokens.fontFamily
                  font.pixelSize: cardTokens.fontBody
                }

                Repeater {
                  model: sectionBox.modelData.ids

                  delegate: IndicatorRow {
                    required property string modelData

                    host: root
                    rowId: modelData
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // "3 on" / "None on" in the header; a warning glyph and the risk tone when
  // something sensitive is on.
  component SummaryPill: Rectangle {
    id: pill

    readonly property bool risky: root.summary.urgentCount > 0
    readonly property bool none: root.summary.on === 0

    implicitHeight: cardTokens.pillHeight
    implicitWidth: pillRow.implicitWidth + 2 * cardTokens.sp2
    height: implicitHeight
    width: implicitWidth
    radius: height / 2
    color: risky ? cardTokens.urgentTintStrong : none ? "transparent" : cardTokens.accentTint
    border.width: none && !risky ? cardTokens.outlineWidth : 0
    border.color: cardTokens.outline

    Accessible.role: Accessible.StaticText
    Accessible.name: root.summary.accessibleText

    Row {
      id: pillRow
      anchors.centerIn: parent
      spacing: cardTokens.sp1

      Text {
        visible: pill.risky
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: cardTokens.glyphAlert
        color: cardTokens.urgentText
        font.family: cardTokens.fontFamily
        font.pixelSize: cardTokens.fontBody
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.summary.text
        color: pill.risky ? cardTokens.urgentText : pill.none ? cardTokens.textSecondary : cardTokens.text
        font.family: cardTokens.fontFamily
        font.pixelSize: cardTokens.fontBody
        font.weight: pill.none ? Font.Medium : Font.DemiBold
      }
    }
  }
}
