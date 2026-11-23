import QtQuick
import qs.Commons
import "DoctorModel.js" as Model
import "I18n.js" as I18n
import "../orbital.ui" as OrbitalUi

// UsagePanel.qml - the "what is using your computer" card (design/doctor-usage-panel.md).
// Pure view: every number, sort rule, state and sentence comes from DoctorModel.js through the
// properties below; clicks leave as signals. It fills the content area of a KeyboardPanel card.
//
// Keyboard (documented in README): Tab walks Back, Live/Paused pill, NAME, MEMORY, CPU, the rows
// (one stop each) and "Open in terminal". On a row Enter/Space toggle, Right expands, Left
// collapses, Up/Down move, Home/End jump; Up from the first row goes to the NAME heading.
// Esc is handled by the owner (it closes the layer in focus).
Item {
  id: view
  focus: true

  // ---- Injected by Panel.qml ----
  property var tokens: null
  property var tones: ({})
  property int fsTitle: 14
  property int fsBody: 12
  property int fsLabel: 11
  property int sp1: 4
  property int sp2: 8
  property int sp3: 12
  property int pad: 0                      // inner margin (tokens.padding)

  property string viewState: "loading"     // Model.usageViewState
  property var summary: null
  property var programsByKey: ({})
  property var orderKeys: []
  property var maxima: ({ memory: 0, cpu: 0 })
  property bool measuring: false
  property var sort: ({ key: "memory", dir: "desc" })
  property string expandedKey: ""
  property string footerText: ""
  property string staleText: ""
  property var errorInfo: ({ reason: "", technical: "" })
  property var limits: ({ memWarn: 85, memCrit: 93 })
  property real capHeight: 0               // card height cap (Model.cardMaxHeight); 0 = unknown
  property real chromeHeight: 0            // card insets around the content
  property var terminateState: ({ entries: {} })
  property bool hasConfirmTerminate: false
  property bool terminateInteracting: false

  signal sortRequested(string key)
  signal toggleRequested(string key)
  signal pauseToggled()
  signal backRequested()
  signal retryRequested()
  signal terminalRequested()
  signal escapePressed()
  signal terminatePressed(string targetId, var targets, real memoryBytes, bool estimated)
  signal stopServicePressed(string targetId)
  signal startServicePressed(string targetId)
  signal copyRequested(string text)
  signal terminateCancelled(string targetId)
  signal terminateDismissed(string targetId)

  // ---- Derived ----
  readonly property color textSecondary: tones.textSecondary
  readonly property color warning: tones.warning
  readonly property color success: tones.success
  readonly property string monoFont: "JetBrainsMono Nerd Font, monospace"
  readonly property int targetMin: Style.space(28)
  readonly property bool tableShown: viewState === "loading" || viewState === "measuring" || viewState === "live"
    || viewState === "paused" || viewState === "stale"
  readonly property bool summaryShown: viewState !== "error"
  readonly property bool loading: viewState === "loading"
  readonly property bool listInteracting: listHover.hovered || focusedKey !== "" || terminateInteracting
  property string focusedKey: ""
  readonly property bool animate: !Style.reduceMotion

  // Natural height of the card content, so the owner can size the card (it caps it)
  readonly property var orphanResults: Model.usageTerminateOrphanDisplays(terminateState, programsByKey, I18n.detectLocale())
  readonly property real bodyHeight: loading ? headingRow.height + sp1 + skeletonRows.implicitHeight
    : (tableShown ? headingRow.height + (orphanBanner.visible ? orphanBanner.implicitHeight + sp2 : 0) + list.contentHeight : stateBox.implicitHeight)
  readonly property real naturalHeight: pad * 2 + topColumn.implicitHeight + sp3 + bodyHeight
    + (tableShown ? sp3 + footerColumn.implicitHeight : 0)
  // Full summary needs: everything fixed + the parts the compact form hides
  readonly property real hiddenWhenCompact: (summary && !loading ? legend.implicitHeight + sentence.implicitHeight + sp1 * 2 : 0)
    + footNote.implicitHeight
  readonly property real fixedFullHeight: chromeHeight + pad * 2 + topColumn.implicitHeight + sp3 * 2 + footerColumn.implicitHeight
    + (compact ? hiddenWhenCompact : 0)
  readonly property bool compact: Model.usageNeedsCompactSummary(capHeight, fixedFullHeight)

  onVisibleChanged: {
    if (!visible && hasConfirmTerminate) terminateCancelled("")
  }

  Keys.onEscapePressed: function(event) {
    if (view.hasConfirmTerminate) {
      view.terminateCancelled("")
      event.accepted = true
      return
    }
    view.escapePressed()
    event.accepted = true
  }

  // Click on empty card background cancels any active inline confirmation
  MouseArea {
    z: -1
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton
    onClicked: if (view.hasConfirmTerminate) view.terminateCancelled("")
  }

  function focusFirstRow() {
    var first = view.orderKeys.length > 0 ? 0 : -1
    if (first >= 0) view.focusRow(first)
    else headName.forceActiveFocus()
  }

  function focusRow(index) {
    if (index < 0 || index >= view.orderKeys.length) return
    list.positionViewAtIndex(index, ListView.Contain)
    Qt.callLater(function() {
      var item = list.itemAtIndex(index)
      if (item) item.forceActiveFocus()
    })
  }

  // Keep a freshly opened row on screen
  onExpandedKeyChanged: {
    if (expandedKey === "") return
    var idx = view.orderKeys.indexOf(expandedKey)
    if (idx >= 0) Qt.callLater(function() { list.positionViewAtIndex(idx, ListView.Contain) })
  }

  // ---- Small building blocks ----

  component UIcon: OrbitalUi.OrbitalIcon {
    source: Model.LOCAL_ICONS.indexOf(name) !== -1 ? Qt.resolvedUrl("icons/" + name + ".svg") : ""
  }

  // Hover tooltip, shown above its parent after a short delay (clamped inside view width).
  // Accepts externalHovered from a sibling MouseArea so hover & cursorShape stay owned by the button.
  component Tip: Item {
    id: tip
    property string text: ""
    property bool externalHovered: false
    property real tipX: 0
    readonly property bool isHovered: externalHovered || tipHover.hovered
    anchors.fill: parent
    z: 30
    onIsHoveredChanged: {
      if (isHovered && tip.text !== "") {
        var w = Math.min(tipProbe.implicitWidth + view.sp3, Style.space(260))
        var left = tip.mapToItem(view, 0, 0).x
        tip.tipX = Math.min(0, view.width - view.sp2 - (left + w))
      }
    }
    HoverHandler {
      id: tipHover
      enabled: tip.text !== "" && !tip.externalHovered
    }
    Timer {
      id: tipDelay
      interval: Model.USAGE_HOVER_TIP_DELAY_MS
      running: tip.isHovered && tip.text !== ""
    }
    Rectangle {
      visible: tip.text !== "" && tip.isHovered && !tipDelay.running
      z: 30
      x: tip.tipX
      y: -height - view.sp1
      width: Math.min(tipProbe.implicitWidth + view.sp3, Style.space(260))
      height: tipLabel.implicitHeight + view.sp2
      radius: Style.space(6)
      color: view.tokens.surface
      border.color: view.tokens.outline
      border.width: 1
      Text {
        id: tipLabel
        anchors.centerIn: parent
        width: parent.width - view.sp3
        text: tip.text
        wrapMode: Text.WordWrap
        color: view.tokens.text
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsBody
      }
    }
    Text {
      id: tipProbe
      visible: false
      text: tip.text
      font.family: view.tokens.fontFamily
      font.pixelSize: view.fsBody
    }
  }

  // Placeholder block while data is not there yet (pulses; static with reduced motion)
  component Skeleton: Rectangle {
    radius: Style.space(4)
    color: view.tokens.alpha(view.tokens.text, 0.10)
    SequentialAnimation on opacity {
      running: view.animate && parent !== null && view.visible
      loops: Animation.Infinite
      NumberAnimation { from: 1.0; to: 0.5; duration: Style.duration(800); easing.type: Easing.InOutSine }
      NumberAnimation { from: 0.5; to: 1.0; duration: Style.duration(800); easing.type: Easing.InOutSine }
    }
  }

  // 2px accent focus ring drawn just inside its parent (the list clips nothing)
  component FocusRing: Rectangle {
    visible: parent.activeFocus
    anchors.fill: parent
    anchors.margins: 1
    radius: Math.max(0, parent.radius - 1)
    color: "transparent"
    border.color: view.tokens.accent
    border.width: 2
  }

  // Neutral button (retry, terminal): tone from tokens, 26 high
  component ActionButton: Rectangle {
    id: ab
    property string iconName: ""
    property string label: ""
    property string tip: ""
    property bool ghost: false
    signal activated()
    readonly property var toneSpec: view.tokens.tone("neutral", abMouse.containsMouse)
    height: Style.space(26)
    width: abRow.implicitWidth + view.sp3 * 2
    radius: Style.space(6)
    color: abMouse.pressed ? view.tokens.alpha(view.tokens.text, 0.11) : (ghost ? "transparent" : toneSpec.fill)
    border.color: ghost ? view.tokens.outline : toneSpec.border
    border.width: 1
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: ab.label
    Keys.onReturnPressed: ab.activated()
    Keys.onEnterPressed: ab.activated()
    Keys.onSpacePressed: ab.activated()
    FocusRing {}
    MouseArea {
      id: abMouse
      z: 1
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: ab.activated()
    }
    Row {
      id: abRow
      anchors.centerIn: parent
      spacing: view.sp1 + 2
      UIcon { size: 14; name: ab.iconName; tint: view.tokens.text; anchors.verticalCenter: parent.verticalCenter }
      Text {
        text: ab.label
        color: view.tokens.text
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsBody
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }
    }
    Tip { text: ab.tip; externalHovered: abMouse.containsMouse }
  }

  // Compact "Close" button in the row / process action column (idle phase only)
  component TerminateTrigger: Rectangle {
    id: tt
    property string label: I18n.t("Close")
    property string accessibleName: label
    property bool disabled: false
    property string tip: ""
    signal activated()
    readonly property var toneSpec: view.tokens.tone("neutral", !tt.disabled && ttMouse.containsMouse)
    height: Style.space(24)
    width: Math.min(Model.USAGE_ACTION_COLUMN_WIDTH - view.sp1, ttLabel.implicitWidth + view.sp2 * 2)
    radius: Style.space(6)
    opacity: tt.disabled ? 0.42 : 1.0
    color: !tt.disabled && ttMouse.pressed ? view.tokens.alpha(view.tokens.text, 0.12) : toneSpec.fill
    border.color: !tt.disabled && ttMouse.containsMouse ? view.tokens.alpha(view.tokens.text, 0.35) : toneSpec.border
    border.width: 1
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: tt.accessibleName
    Keys.onReturnPressed: function(event) { if (!tt.disabled) tt.activated(); event.accepted = true }
    Keys.onEnterPressed: function(event) { if (!tt.disabled) tt.activated(); event.accepted = true }
    Keys.onSpacePressed: function(event) { if (!tt.disabled) tt.activated(); event.accepted = true }
    Keys.onEscapePressed: function(event) {
      if (view.hasConfirmTerminate) { view.terminateCancelled(""); event.accepted = true }
    }
    FocusRing {}
    MouseArea {
      id: ttMouse
      z: 1
      anchors.fill: parent
      anchors.margins: -view.sp1
      hoverEnabled: true
      preventStealing: true
      cursorShape: tt.disabled ? Qt.ForbiddenCursor : Qt.PointingHandCursor
      onPressed: function(mouse) { mouse.accepted = true }
      onClicked: function(mouse) {
        mouse.accepted = true
        if (!tt.disabled) tt.activated()
      }
    }
    Text {
      id: ttLabel
      anchors.centerIn: parent
      text: tt.label
      color: tt.toneSpec.text
      font.family: view.tokens.fontFamily
      font.pixelSize: view.fsLabel
      font.bold: true
    }
    Tip { text: tt.tip; externalHovered: ttMouse.containsMouse }
  }

  // Compact "Copy" button for restart command hints (shows brief "Copied" feedback)
  component CopyButton: Rectangle {
    id: cb
    property string value: ""
    property string label: I18n.t("Copy")
    property string copiedLabel: I18n.t("Copied")
    property bool copied: false
    readonly property var toneSpec: view.tokens.tone("neutral", cbMouse.containsMouse)
    visible: value !== ""
    width: cbText.implicitWidth + view.sp2 * 2
    height: Style.space(24)
    radius: Style.space(6)
    color: cbMouse.pressed ? view.tokens.alpha(view.tokens.text, 0.12) : toneSpec.fill
    border.color: cbMouse.containsMouse ? view.tokens.alpha(view.tokens.text, 0.35) : toneSpec.border
    border.width: 1
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: cb.copied ? cb.copiedLabel : cb.label
    function trigger() {
      if (!cb.value) return
      view.copyRequested(cb.value)
      cb.copied = true
      cbReset.restart()
    }
    Timer {
      id: cbReset
      interval: 1500
      onTriggered: cb.copied = false
    }
    Keys.onReturnPressed: function(event) { cb.trigger(); event.accepted = true }
    Keys.onEnterPressed: function(event) { cb.trigger(); event.accepted = true }
    Keys.onSpacePressed: function(event) { cb.trigger(); event.accepted = true }
    FocusRing {}
    MouseArea {
      id: cbMouse
      z: 1
      anchors.fill: parent
      hoverEnabled: true
      preventStealing: true
      cursorShape: Qt.PointingHandCursor
      onPressed: function(mouse) { mouse.accepted = true }
      onClicked: function(mouse) {
        mouse.accepted = true
        cb.trigger()
      }
    }
    Text {
      id: cbText
      anchors.centerIn: parent
      text: cb.copied ? cb.copiedLabel : cb.label
      color: cb.copied ? view.success : cb.toneSpec.text
      font.family: view.tokens.fontFamily
      font.pixelSize: view.fsLabel
      font.bold: true
    }
  }

  // Compact secondary button inside TerminateBar ("Stop service", "Start again").
  component SecondaryBarButton: Rectangle {
    id: sb
    property string label: ""
    property string accessibleName: label
    signal activated()
    signal escapePressed()
    readonly property var toneSpec: view.tokens.tone("neutral", sbMouse.containsMouse)
    width: Math.min(parent ? parent.width : 200, sbText.implicitWidth + view.sp2 * 2)
    height: Style.space(24)
    radius: Style.space(6)
    color: sbMouse.pressed ? view.tokens.alpha(view.tokens.text, 0.12) : toneSpec.fill
    border.color: sbMouse.containsMouse ? view.tokens.alpha(view.tokens.text, 0.35) : toneSpec.border
    border.width: 1
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: sb.accessibleName || sb.label
    Keys.onReturnPressed: function(event) { sb.activated(); event.accepted = true }
    Keys.onEnterPressed: function(event) { sb.activated(); event.accepted = true }
    Keys.onSpacePressed: function(event) { sb.activated(); event.accepted = true }
    Keys.onEscapePressed: function(event) { sb.escapePressed(); event.accepted = true }
    FocusRing {}
    MouseArea {
      id: sbMouse
      z: 1
      anchors.fill: parent
      hoverEnabled: true
      preventStealing: true
      cursorShape: Qt.PointingHandCursor
      onPressed: function(mouse) { mouse.accepted = true }
      onClicked: function(mouse) {
        mouse.accepted = true
        sb.activated()
      }
    }
    Text {
      id: sbText
      anchors.centerIn: parent
      text: sb.label
      color: sb.toneSpec.text
      font.family: view.tokens.fontFamily
      font.pixelSize: view.fsLabel
      font.bold: true
    }
  }

  // Inline confirmation, pending ("Closing…"), Force quit, Done, or Error + "Try again" bar
  component TerminateBar: Rectangle {
    id: tb
    property string titleText: ""
    property var spec: ({
      phase: "idle", buttonLabel: "", cancelVisible: false, cancelLabel: "",
      stopServiceVisible: false, stopServiceLabel: "", stopServiceAccessibleName: "",
      startServiceVisible: false, startServiceLabel: "", startServiceAccessibleName: "",
      statusText: "", serviceText: "", hintText: "", copyValue: "", copyLabel: "", copiedLabel: "",
      tone: "neutral", busy: false, accessibleName: ""
    })
    property real maxWidth: 300
    signal activated()
    signal stopServicePressed()
    signal startServicePressed()
    signal cancelled()
    readonly property string phase: spec.phase || "idle"
    readonly property bool isConfirm: phase === "confirm" || phase === "forceConfirm" || phase === "stopConfirm" || phase === "startConfirm"
    visible: phase !== "idle"
    width: maxWidth
    implicitHeight: visible ? tbFlow.implicitHeight + view.sp1 * 2 : 0
    height: implicitHeight
    radius: Style.space(6)
    color: view.tokens.alpha(view.tokens.text, 0.04)
    border.color: spec.tone === "danger" ? view.tokens.alpha(view.tokens.dangerBase, tb.isConfirm ? 0.85 : 0.45) : view.tokens.outline
    border.width: tb.isConfirm ? 2 : 1

    onPhaseChanged: {
      if (tb.isConfirm || phase === "forcePrompt" || phase === "error") {
        Qt.callLater(function() { if (tb.visible && tbBtn.activeFocusOnTab) tbBtn.forceActiveFocus() })
      }
    }

    // Swallow clicks on bar padding/text so they never fall through to the card background cancel area
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      onClicked: function(mouse) { mouse.accepted = true }
    }

    Flow {
      id: tbFlow
      x: view.sp2
      y: view.sp1
      width: parent.width - view.sp2 * 2
      spacing: view.sp2

      Text {
        visible: tb.titleText !== ""
        text: tb.titleText
        color: view.tokens.text
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        font.bold: true
        height: Style.space(24)
        verticalAlignment: Text.AlignVCenter
      }

      Text {
        visible: (tb.spec.serviceText || "") !== ""
        text: tb.spec.serviceText || ""
        color: view.warning
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        wrapMode: Text.WordWrap
        width: tbFlow.width
      }

      Text {
        visible: (tb.spec.statusText || "") !== ""
        text: tb.spec.statusText || ""
        color: view.tokens.dangerText
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        font.bold: true
        wrapMode: Text.WordWrap
        width: Math.min(tbStatusProbe.implicitWidth, tbFlow.width)
        height: Math.max(Style.space(24), implicitHeight)
        verticalAlignment: Text.AlignVCenter
      }
      Text {
        id: tbStatusProbe
        visible: false
        text: tb.spec.statusText || ""
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        font.bold: true
      }

      Rectangle {
        id: tbBtn
        readonly property bool isDanger: tb.spec.tone === "danger"
        readonly property var toneSpec: view.tokens.tone(isDanger ? "danger" : "neutral", tbMouse.containsMouse && !tb.spec.busy)
        readonly property real maxBtnWidth: tbFlow.width
        readonly property real iconW: tb.spec.busy ? (12 + view.sp1) : 0
        width: Math.min(maxBtnWidth, tbLabelProbe.implicitWidth + iconW + view.sp2 * 2)
        height: Math.max(Style.space(24), tbLabel.implicitHeight + view.sp1 * 2)
        radius: Style.space(6)
        color: tbMouse.pressed && !tb.spec.busy ? view.tokens.alpha(view.tokens.text, 0.11) : toneSpec.fill
        border.color: isDanger ? view.tokens.alpha(view.tokens.dangerBase, tb.isConfirm ? 0.90 : 0.55) : toneSpec.border
        border.width: tb.isConfirm ? 2 : 1
        opacity: tb.spec.busy ? 0.85 : 1.0
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: tb.spec.accessibleName || tb.spec.buttonLabel || ""
        Keys.onReturnPressed: function(event) { if (!tb.spec.busy) tb.activated(); event.accepted = true }
        Keys.onEnterPressed: function(event) { if (!tb.spec.busy) tb.activated(); event.accepted = true }
        Keys.onSpacePressed: function(event) { if (!tb.spec.busy) tb.activated(); event.accepted = true }
        Keys.onEscapePressed: function(event) {
          if (tb.spec.cancelVisible) { tb.cancelled(); event.accepted = true }
        }
        FocusRing {}
        MouseArea {
          id: tbMouse
          anchors.fill: parent
          enabled: !tb.spec.busy
          hoverEnabled: true
          preventStealing: true
          cursorShape: tb.spec.busy ? Qt.WaitCursor : Qt.PointingHandCursor
          onPressed: function(mouse) { mouse.accepted = true }
          onClicked: function(mouse) {
            mouse.accepted = true
            tb.activated()
          }
        }
        Text {
          id: tbLabelProbe
          visible: false
          text: tb.spec.buttonLabel || ""
          font.family: view.tokens.fontFamily
          font.pixelSize: view.fsLabel
          font.bold: true
        }
        Row {
          x: view.sp2
          anchors.verticalCenter: parent.verticalCenter
          spacing: view.sp1
          UIcon {
            visible: tb.spec.busy === true
            size: 12
            name: "process-working-symbolic"
            tint: tbBtn.toneSpec.text
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            id: tbLabel
            width: Math.min(tbLabelProbe.implicitWidth, tbBtn.maxBtnWidth - view.sp2 * 2 - tbBtn.iconW)
            text: tb.spec.buttonLabel || ""
            color: tbBtn.toneSpec.text
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsLabel
            font.bold: true
            wrapMode: Text.WordWrap
            anchors.verticalCenter: parent.verticalCenter
          }
        }
      }

      SecondaryBarButton {
        id: tbStopServiceBtn
        visible: tb.spec.stopServiceVisible === true
        label: tb.spec.stopServiceLabel || ""
        accessibleName: tb.spec.stopServiceAccessibleName || tb.spec.stopServiceLabel || ""
        onActivated: tb.stopServicePressed()
        onEscapePressed: if (tb.spec.cancelVisible) tb.cancelled()
      }

      SecondaryBarButton {
        id: tbStartServiceBtn
        visible: tb.spec.startServiceVisible === true
        label: tb.spec.startServiceLabel || ""
        accessibleName: tb.spec.startServiceAccessibleName || tb.spec.startServiceLabel || ""
        onActivated: tb.startServicePressed()
        onEscapePressed: if (tb.spec.cancelVisible) tb.cancelled()
      }

      Rectangle {
        id: tbCancel
        visible: tb.spec.cancelVisible === true
        width: tbCancelText.implicitWidth + view.sp2 * 2
        height: Style.space(24)
        radius: Style.space(6)
        color: tbCancelMouse.containsMouse ? view.tokens.alpha(view.tokens.text, 0.08) : "transparent"
        border.color: tbCancelMouse.containsMouse ? view.tokens.outline : "transparent"
        border.width: 1
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: tb.spec.cancelLabel || I18n.t("Cancel")
        Keys.onReturnPressed: function(event) { tb.cancelled(); event.accepted = true }
        Keys.onEnterPressed: function(event) { tb.cancelled(); event.accepted = true }
        Keys.onSpacePressed: function(event) { tb.cancelled(); event.accepted = true }
        Keys.onEscapePressed: function(event) { tb.cancelled(); event.accepted = true }
        FocusRing {}
        MouseArea {
          id: tbCancelMouse
          anchors.fill: parent
          hoverEnabled: true
          preventStealing: true
          cursorShape: Qt.PointingHandCursor
          onPressed: function(mouse) { mouse.accepted = true }
          onClicked: function(mouse) {
            mouse.accepted = true
            tb.cancelled()
          }
        }
        Text {
          id: tbCancelText
          anchors.centerIn: parent
          text: tb.spec.cancelLabel || I18n.t("Cancel")
          color: view.textSecondary
          font.family: view.tokens.fontFamily
          font.pixelSize: view.fsLabel
        }
      }

      Text {
        visible: (tb.spec.hintText || "") !== ""
        width: Math.min(tbHintProbe.implicitWidth, tbFlow.width)
        text: tb.spec.hintText || ""
        color: view.textSecondary
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        wrapMode: Text.WordWrap
        verticalAlignment: Text.AlignVCenter
        height: Math.max(Style.space(24), implicitHeight)
      }
      Text {
        id: tbHintProbe
        visible: false
        text: tb.spec.hintText || ""
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
      }

      CopyButton {
        value: tb.spec.copyValue || ""
        label: tb.spec.copyLabel || I18n.t("Copy")
        copiedLabel: tb.spec.copiedLabel || I18n.t("Copied")
      }
    }
  }

  // One heading of the table: full-column hit area, sort glyph, aria-sort equivalent
  component HeadButton: Rectangle {
    id: hb
    property string sortKey: ""
    property string label: ""
    property string tip: ""
    property bool numeric: false
    property bool softDisabled: false          // stays focusable so a screen reader can say why
    readonly property bool active: view.sort.key === sortKey
    height: view.targetMin
    radius: Style.space(6)
    color: hbMouse.containsMouse && !softDisabled ? view.tokens.alpha(view.tokens.text, 0.08) : "transparent"
    activeFocusOnTab: true
    opacity: softDisabled ? 0.5 : 1.0
    Accessible.role: Accessible.Button
    Accessible.name: hb.label
    Keys.onReturnPressed: hb.fire()
    Keys.onEnterPressed: hb.fire()
    Keys.onSpacePressed: hb.fire()
    Keys.onDownPressed: view.focusFirstRow()
    function fire() {
      if (softDisabled) return
      if (view.hasConfirmTerminate) view.terminateCancelled("")
      view.sortRequested(sortKey)
    }
    FocusRing {}
    MouseArea {
      id: hbMouse
      z: 1
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: hb.softDisabled ? Qt.ArrowCursor : Qt.PointingHandCursor
      onClicked: hb.fire()
    }
    Row {
      anchors.verticalCenter: parent.verticalCenter
      anchors.left: hb.numeric ? undefined : parent.left
      anchors.right: hb.numeric ? parent.right : undefined
      anchors.leftMargin: view.sp2
      anchors.rightMargin: view.sp2
      layoutDirection: hb.numeric ? Qt.RightToLeft : Qt.LeftToRight
      spacing: view.sp1
      Text {
        text: hb.label.toUpperCase()
        color: hb.active ? view.tokens.text : view.textSecondary
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        font.bold: true
        font.letterSpacing: view.fsLabel * 0.06
        anchors.verticalCenter: parent.verticalCenter
      }
      UIcon {
        size: 12
        name: hb.active ? (view.sort.dir === "asc" ? "arrow-up-symbolic" : "arrow-down-symbolic") : "sort-symbolic"
        tint: hb.active ? view.tokens.text : view.textSecondary
        opacity: hb.active ? 1.0 : 0.6
        anchors.verticalCenter: parent.verticalCenter
      }
    }
    Tip { text: hb.tip; externalHovered: hbMouse.containsMouse }
  }

  // Memory bar: Programs (solid) | Compressed (stripes) | System (dim) | Free (track). Colour is
  // never the only cue: stripes vs solid here, names and values in the legend.
  component StackBar: Item {
    id: sb
    property var fractions: ({ programs: 0, compressed: 0, system: 0 })
    property real warn: 0
    property real crit: 0
    readonly property real stripe: Math.max(1, Style.space(3))
    readonly property real minSegment: 2
    function px(fraction) { return fraction > 0 ? Math.max(minSegment, Math.round(fraction * width)) : 0 }
    readonly property real wProg: px(fractions.programs)
    readonly property real wComp: Math.min(px(fractions.compressed), Math.max(0, width - wProg))
    readonly property real wSys: Math.min(px(fractions.system), Math.max(0, width - wProg - wComp))
    height: Style.space(10)
    Accessible.role: Accessible.Graphic
    Accessible.name: view.summary ? Model.usageMemoryBarName(view.summary) : ""

    Rectangle {
      anchors.fill: parent
      radius: Style.space(2)
      color: view.tokens.alpha(view.tokens.text, 0.14)
    }
    Item {
      anchors.fill: parent
      clip: true
      Rectangle { x: 0; width: sb.wProg; height: parent.height; color: view.textSecondary }
      Item {
        x: sb.wProg
        width: sb.wComp
        height: parent.height
        clip: true
        Repeater {
          model: Math.ceil(sb.wComp / (sb.stripe * 2))
          Rectangle {
            required property int index
            x: index * sb.stripe * 2
            width: sb.stripe
            height: parent.height
            color: view.textSecondary
          }
        }
      }
      Rectangle { x: sb.wProg + sb.wComp; width: sb.wSys; height: parent.height; color: view.tokens.alpha(view.tokens.text, 0.45) }
    }
    Rectangle {
      visible: sb.warn > 0 && sb.warn < 100
      width: 1
      height: parent.height
      x: Math.round(parent.width * sb.warn / 100.0)
      color: view.tokens.alpha(view.tokens.text, 0.55)
    }
    Rectangle {
      visible: sb.crit > 0 && sb.crit < 100
      width: 1
      height: parent.height
      x: Math.round(parent.width * sb.crit / 100.0)
      color: view.tokens.alpha(view.tokens.text, 0.55)
    }
  }

  // Divider line, same colour as the Doctor's
  component Divider: Rectangle {
    height: 1
    color: view.tokens.alpha(view.tokens.text, 0.28)
  }

  // ===========================================================================
  // Top block: header, summary, stale banner (fixed, never scrolls)
  // ===========================================================================
  Column {
    id: topColumn
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.margins: view.pad
    spacing: view.sp3

    // ---- Header ----
    Row {
      id: headerRow
      width: parent.width
      height: Style.space(38)
      spacing: view.sp2

      Rectangle {
        id: backButton
        width: view.targetMin
        height: view.targetMin
        radius: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        color: backMouse.containsMouse ? view.tokens.alpha(view.tokens.text, 0.10) : "transparent"
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: I18n.t("Back to Doctor")
        Keys.onReturnPressed: { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.backRequested() }
        Keys.onEnterPressed: { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.backRequested() }
        Keys.onSpacePressed: { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.backRequested() }
        FocusRing {}
        MouseArea {
          id: backMouse
          z: 1
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.backRequested() }
        }
        UIcon { anchors.centerIn: parent; size: 16; name: "chevron-left-symbolic"; tint: view.tokens.text }
        Tip { text: I18n.t("Back to Doctor"); externalHovered: backMouse.containsMouse }
      }

      UIcon {
        id: headerIcon
        size: 22
        name: "usage-symbolic"
        tint: view.tokens.accent
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: headerTitle
        text: I18n.t("WHAT IS USING YOUR COMPUTER")
        color: view.tokens.text
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsTitle
        font.bold: true
        wrapMode: Text.WordWrap
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - backButton.width - headerIcon.width - (pill.visible ? pill.width : 0) - parent.spacing * (pill.visible ? 3 : 2)
      }

      // Live / Paused / Stale pill. Live and Paused toggle; Stale only informs.
      Rectangle {
        id: pill
        visible: view.viewState === "measuring" || view.viewState === "live" || view.viewState === "paused" || view.viewState === "stale"
        readonly property bool stale: view.viewState === "stale"
        readonly property bool isPaused: view.viewState === "paused"
        anchors.verticalCenter: parent.verticalCenter
        height: Style.space(26)
        width: pillRow.implicitWidth + view.sp3 + view.sp1
        radius: height / 2
        color: pillMouse.containsMouse && !stale ? view.tokens.alpha(view.tokens.text, 0.10) : view.tokens.alpha(view.tokens.text, 0.05)
        border.color: stale ? view.tokens.alpha(view.warning, 0.45) : view.tokens.outline
        border.width: 1
        activeFocusOnTab: !stale
        Accessible.role: Accessible.Button
        Accessible.name: stale ? I18n.t("Stale") : (isPaused ? I18n.t("Paused") : I18n.t("Live"))
        Keys.onReturnPressed: if (!stale) { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.pauseToggled() }
        Keys.onEnterPressed: if (!stale) { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.pauseToggled() }
        Keys.onSpacePressed: if (!stale) { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.pauseToggled() }
        FocusRing {}
        MouseArea {
          id: pillMouse
          z: 1
          anchors.fill: parent
          enabled: !pill.stale
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.pauseToggled() }
        }
        Row {
          id: pillRow
          anchors.centerIn: parent
          spacing: view.sp1 + 2
          Rectangle {
            visible: !pill.stale && !pill.isPaused
            width: Style.space(8)
            height: width
            radius: width / 2
            color: view.success
            anchors.verticalCenter: parent.verticalCenter
            SequentialAnimation on opacity {
              running: view.animate && pill.visible && !pill.stale && !pill.isPaused
              loops: Animation.Infinite
              NumberAnimation { from: 1.0; to: 0.35; duration: Style.duration(900); easing.type: Easing.InOutSine }
              NumberAnimation { from: 0.35; to: 1.0; duration: Style.duration(900); easing.type: Easing.InOutSine }
            }
          }
          UIcon {
            visible: pill.stale || pill.isPaused
            size: 12
            name: pill.stale ? "dialog-warning-symbolic" : "play-symbolic"
            tint: pill.stale ? view.warning : view.tokens.text
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: pill.stale ? I18n.t("Stale") : (pill.isPaused ? I18n.t("Paused") : I18n.t("Live"))
            color: pill.stale ? view.warning : view.tokens.text
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsLabel
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }
        }
        Tip {
          externalHovered: pillMouse.containsMouse
          text: pill.stale ? I18n.t("Showing old data. The next refresh may fix it.")
            : (pill.isPaused ? I18n.t("Paused. Click to resume updates.")
            : I18n.t("Updates every %d seconds. Click to pause.", [Math.round(Model.USAGE_REFRESH_MS / 1000)]))
        }
      }
    }

    // ---- Summary: skeleton while loading, real numbers otherwise ----
    Column {
      id: summaryColumn
      visible: view.summaryShown
      width: parent.width
      spacing: view.sp3

      // Loading skeleton
      Column {
        visible: view.loading
        width: parent.width
        spacing: view.sp2
        Skeleton { width: parent.width * 0.6; height: view.fsBody + 2 }
        Skeleton { width: parent.width; height: Style.space(10) }
        Skeleton { width: parent.width * 0.85; height: view.fsLabel + 1 }
        Skeleton { width: parent.width * 0.5; height: view.fsBody + 2 }
        Skeleton { width: parent.width; height: Style.space(8) }
      }

      // Memory
      Column {
        visible: !view.loading && view.summary !== null
        width: parent.width
        spacing: view.sp1 + 2

        Item {
          width: parent.width
          height: Math.max(memLabel.implicitHeight, memValue.implicitHeight)
          Text {
            id: memLabel
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("Memory")
            color: view.tokens.text
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsBody
            font.bold: true
          }
          Text {
            id: memValue
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - memLabel.width - view.sp2
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.WordWrap
            textFormat: Text.StyledText
            readonly property string tierColor: !view.summary || view.summary.tier === "ok" ? String(view.tokens.text)
              : String(Model.tierColor(view.summary.tier, view.tones, true))
            text: view.summary ? Model.usageMemorySummaryText(view.summary,
              "<font color=\"" + tierColor + "\"><b>" + Math.round(view.summary.usedPercent) + "%</b></font>") : ""
            color: view.textSecondary
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsBody
          }
        }

        StackBar {
          width: parent.width
          fractions: view.summary ? view.summary.fractions : ({ programs: 0, compressed: 0, system: 0 })
          warn: view.limits.memWarn
          crit: view.limits.memCrit
        }

        Flow {
          id: legend
          visible: !view.compact
          width: parent.width
          spacing: view.sp3
          Repeater {
            model: view.summary ? [
              { kind: "programs", label: I18n.t("Programs"), bytes: view.summary.programsBytes },
              { kind: "compressed", label: I18n.t("Compressed memory"), bytes: view.summary.compressedBytes },
              { kind: "system", label: I18n.t("System"), bytes: view.summary.systemBytes },
              { kind: "free", label: I18n.t("Free"), bytes: view.summary.freeBytes }
            ] : []
            Row {
              required property var modelData
              spacing: view.sp1 + 2
              Item {
                width: Style.space(10)
                height: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(2)
                  color: modelData.kind === "programs" ? view.textSecondary
                    : (modelData.kind === "system" ? view.tokens.alpha(view.tokens.text, 0.45)
                    : (modelData.kind === "free" ? view.tokens.alpha(view.tokens.text, 0.14) : "transparent"))
                  border.color: modelData.kind === "compressed" ? view.textSecondary : "transparent"
                  border.width: modelData.kind === "compressed" ? 1 : 0
                }
                Rectangle {
                  visible: modelData.kind === "compressed"
                  x: parent.width / 2 - width / 2
                  width: Math.max(1, Style.space(3))
                  height: parent.height
                  color: view.textSecondary
                }
              }
              Text {
                text: modelData.label + " "
                color: view.textSecondary
                font.family: view.tokens.fontFamily
                font.pixelSize: view.fsLabel
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                text: Model.formatUsageGiB(modelData.bytes)
                color: view.tokens.text
                font.family: view.tokens.fontFamily
                font.pixelSize: view.fsLabel
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }
        }

        Text {
          id: sentence
          visible: !view.compact
          width: parent.width
          text: view.summary ? Model.usageCompressedSentence(view.summary) : ""
          color: view.textSecondary
          font.family: view.tokens.fontFamily
          font.pixelSize: view.fsLabel
          wrapMode: Text.WordWrap
        }
      }

      // CPU
      Column {
        visible: !view.loading && view.summary !== null
        width: parent.width
        spacing: view.sp1 + 2

        Item {
          width: parent.width
          height: Math.max(cpuLabel.implicitHeight, cpuValue.implicitHeight)
          Text {
            id: cpuLabel
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: I18n.t("CPU")
            color: view.tokens.text
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsBody
            font.bold: true
          }
          Text {
            id: cpuValue
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: view.summary ? Model.usageCpuSummaryText(view.measuring ? null : view.summary.cpuBusyPercent, view.summary.cores) : ""
            color: view.textSecondary
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsBody
          }
        }

        Item {
          width: parent.width
          height: Style.space(8)
          Accessible.role: Accessible.Graphic
          Accessible.name: I18n.t("Processor use: %s", [cpuValue.text])
          Rectangle {
            anchors.fill: parent
            radius: Style.space(2)
            color: view.tokens.alpha(view.tokens.text, 0.14)
          }
          Rectangle {
            visible: !view.measuring && view.summary !== null
            height: parent.height
            radius: Style.space(2)
            width: view.summary && view.summary.cpuBusyPercent !== null ? parent.width * Math.min(100, view.summary.cpuBusyPercent) / 100.0 : 0
            color: view.textSecondary
          }
          Skeleton {
            visible: view.measuring
            anchors.fill: parent
          }
        }
      }
    }

    // ---- Stale banner ----
    Rectangle {
      id: banner
      visible: view.viewState === "stale"
      width: parent.width
      height: visible ? bannerRow.implicitHeight + view.sp2 * 2 : 0
      radius: Style.space(6)
      color: view.tokens.alpha(view.warning, 0.12)
      border.color: view.tokens.alpha(view.warning, 0.45)
      border.width: 1
      Accessible.role: Accessible.StaticText
      Accessible.name: view.staleText

      Row {
        id: bannerRow
        x: view.sp2
        y: view.sp2
        width: parent.width - view.sp2 * 2
        spacing: view.sp2
        UIcon { id: bannerIcon; size: 16; name: "dialog-warning-symbolic"; tint: view.warning; anchors.verticalCenter: parent.verticalCenter }
        Text {
          text: view.staleText
          color: view.warning
          font.family: view.tokens.fontFamily
          font.pixelSize: view.fsBody
          wrapMode: Text.WordWrap
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - bannerIcon.width - retryInBanner.width - parent.spacing * 2
        }
        ActionButton {
          id: retryInBanner
          iconName: "refresh-symbolic"
          label: I18n.t("Try again")
          anchors.verticalCenter: parent.verticalCenter
          onActivated: view.retryRequested()
        }
      }
    }
  }

  // ===========================================================================
  // Table: column headings (fixed) and the scrolling list
  // ===========================================================================
  Row {
    id: headingRow
    visible: view.tableShown
    anchors.top: topColumn.bottom
    anchors.topMargin: view.sp3
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: view.pad
    anchors.rightMargin: view.pad
    height: visible ? view.targetMin : 0

    HeadButton {
      id: headName
      width: parent.width - Model.USAGE_MEMORY_COLUMN_WIDTH - Model.USAGE_CPU_COLUMN_WIDTH - Model.USAGE_ACTION_COLUMN_WIDTH
      sortKey: "name"
      label: I18n.t("Name")
      tip: I18n.t("Sort by name (A to Z)")
      softDisabled: view.loading
    }
    HeadButton {
      id: headMemory
      width: Model.USAGE_MEMORY_COLUMN_WIDTH
      numeric: true
      sortKey: "memory"
      label: I18n.t("Memory")
      tip: I18n.t("Sort by memory (RAM) in use")
      softDisabled: view.loading
    }
    HeadButton {
      id: headCpu
      width: Model.USAGE_CPU_COLUMN_WIDTH
      numeric: true
      sortKey: "cpu"
      label: I18n.t("CPU")
      tip: view.measuring ? I18n.t("Measuring CPU, available in a few seconds") : I18n.t("Sort by processor use (share of the whole computer)")
      softDisabled: view.loading || view.measuring
    }
    Item {
      width: Model.USAGE_ACTION_COLUMN_WIDTH
      height: 1
    }
  }

  // Loading skeleton rows
  Column {
    id: skeletonRows
    visible: view.loading
    anchors.top: headingRow.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: view.pad + view.sp2
    anchors.rightMargin: view.pad + view.sp2
    anchors.topMargin: view.sp1
    spacing: view.sp2
    Repeater {
      model: Model.USAGE_LIST_MIN_ROWS + 3
      Item {
        required property int index
        width: parent.width
        height: Model.USAGE_ROW_HEIGHT - view.sp2
        Column {
          anchors.verticalCenter: parent.verticalCenter
          spacing: view.sp1
          Skeleton { width: Style.space(120) + (index * 17 % 5) * Style.space(14); height: view.fsBody }
          Skeleton { width: Style.space(70); height: view.fsLabel - 1 }
        }
        Skeleton {
          anchors.right: parent.right
          anchors.rightMargin: Model.USAGE_CPU_COLUMN_WIDTH + Model.USAGE_ACTION_COLUMN_WIDTH
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(56)
          height: view.fsBody
        }
      }
    }
  }

  ListModel {
    id: listModel
  }

  function syncOrderModel() {
    var keys = []
    if (view.orderKeys && typeof view.orderKeys !== "string" && typeof view.orderKeys.length === "number") {
      for (var n = 0; n < view.orderKeys.length; n++) keys.push(view.orderKeys[n])
    }
    var desired = {}
    for (var i = 0; i < keys.length; i++) desired[keys[i]] = true
    for (var r = listModel.count - 1; r >= 0; r--) {
      if (!desired[listModel.get(r).key]) listModel.remove(r, 1)
    }
    for (var idx = 0; idx < keys.length; idx++) {
      var k = keys[idx]
      var foundAt = -1
      for (var j = idx; j < listModel.count; j++) {
        if (listModel.get(j).key === k) { foundAt = j; break }
      }
      if (foundAt === -1) {
        listModel.insert(idx, { key: k })
      } else if (foundAt !== idx) {
        listModel.move(foundAt, idx, 1)
      }
    }
  }

  onOrderKeysChanged: syncOrderModel()
  Component.onCompleted: syncOrderModel()

  // Result feedback for closed programs/processes that already left the process list (kept for 4 s)
  Column {
    id: orphanBanner
    visible: view.tableShown && !view.loading && view.orphanResults.length > 0
    anchors.top: headingRow.bottom
    anchors.topMargin: visible ? view.sp1 : 0
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: view.pad
    anchors.rightMargin: view.pad
    spacing: view.sp1

    Repeater {
      model: view.orphanResults
      TerminateBar {
        required property var modelData
        titleText: modelData.targetName
        maxWidth: orphanBanner.width
        spec: modelData.spec
        onActivated: {
          if (modelData.spec.phase === "done") { view.terminateDismissed(modelData.targetId); return }
          view.terminatePressed(modelData.targetId, [], 0, false)
        }
        onStopServicePressed: view.stopServicePressed(modelData.targetId)
        onStartServicePressed: view.startServicePressed(modelData.targetId)
        onCancelled: {
          if (modelData.spec.phase === "error" || modelData.spec.phase === "forcePrompt" || modelData.spec.phase === "done") {
            view.terminateDismissed(modelData.targetId)
          } else {
            view.terminateCancelled(modelData.targetId)
          }
        }
      }
    }
  }

  ListView {
    id: list
    visible: view.tableShown && !view.loading
    anchors.top: orphanBanner.visible ? orphanBanner.bottom : headingRow.bottom
    anchors.topMargin: orphanBanner.visible ? view.sp1 : 0
    anchors.bottom: footerColumn.top
    anchors.bottomMargin: view.sp3
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: view.pad
    anchors.rightMargin: view.pad
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    cacheBuffer: Model.USAGE_ROW_HEIGHT * 20
    model: listModel
    spacing: 0
    Accessible.role: Accessible.List

    // Hover freezes the order (rows would jump under the pointer)
    HoverHandler { id: listHover }

    delegate: Rectangle {
      id: row
      required property int index
      required property string key
      readonly property var prog: view.programsByKey[key] || null
      readonly property bool open: view.expandedKey === key
      readonly property bool sortedByMemory: view.sort.key === "memory"
      readonly property bool sortedByCpu: view.sort.key === "cpu"
      readonly property var detail: open && prog ? Model.usageDetail(prog, view.sort.key, view.sort.dir) : null
      readonly property string groupTargetId: Model.usageGroupTargetId(key)
      readonly property var groupEntry: Model.usageTerminateEntry(view.terminateState, groupTargetId)
      readonly property var groupSpec: Model.usageTerminateDisplay(
        groupEntry,
        prog ? prog.processCount : 1,
        prog ? prog.memoryBytes : 0,
        prog ? prog.name : "",
        I18n.detectLocale()
      )
      readonly property bool groupConfirming: groupSpec.phase === "confirm" || groupSpec.phase === "forceConfirm" || groupSpec.phase === "stopConfirm" || groupSpec.phase === "startConfirm"
      width: list.width
      height: prog ? head.height + (groupTerminateBar.visible ? groupTerminateBar.implicitHeight + view.sp1 : 0) + (open ? detailColumn.implicitHeight + view.sp2 : 0) : 0
      visible: prog !== null
      radius: Style.space(6)
      color: open || rowMouse.containsMouse ? view.tokens.alpha(view.tokens.text, 0.06) : "transparent"
      border.color: groupConfirming ? view.tokens.dangerBase : (open ? view.tokens.outline : "transparent")
      border.width: groupConfirming ? 2 : (open ? 1 : 0)
      activeFocusOnTab: true
      Accessible.role: Accessible.Button
      Accessible.name: prog ? prog.name : ""

      onActiveFocusChanged: {
        if (activeFocus) view.focusedKey = key
        else if (view.focusedKey === key) view.focusedKey = ""
      }
      Component.onDestruction: if (view.focusedKey === key) view.focusedKey = ""

      function toggle() { view.toggleRequested(key) }
      Keys.onReturnPressed: toggle()
      Keys.onEnterPressed: toggle()
      Keys.onSpacePressed: toggle()
      Keys.onRightPressed: if (!open) toggle()
      Keys.onLeftPressed: if (open) toggle()
      Keys.onDownPressed: view.focusRow(index + 1)
      Keys.onUpPressed: {
        if (index === 0) headName.forceActiveFocus()
        else view.focusRow(index - 1)
      }
      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Home) { view.focusRow(0); event.accepted = true }
        else if (event.key === Qt.Key_End) { view.focusRow(view.orderKeys.length - 1); event.accepted = true }
      }

      MouseArea {
        id: rowMouse
        x: 0
        y: 0
        width: groupCloseBtn.visible ? Math.max(0, parent.width - Model.USAGE_ACTION_COLUMN_WIDTH) : parent.width
        height: head.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          if (view.hasConfirmTerminate && !row.groupConfirming) view.terminateCancelled("")
          row.forceActiveFocus()
          row.toggle()
        }
      }
      FocusRing {}

      // Collapsed row
      Item {
        id: head
        width: parent.width
        height: Math.max(Style.space(40), nameBlock.implicitHeight + view.sp2 * 2, Model.USAGE_ROW_HEIGHT - 2)

        UIcon {
          id: chevron
          x: view.sp2
          anchors.verticalCenter: parent.verticalCenter
          size: 12
          name: "chevron-right-symbolic"
          tint: view.textSecondary
          rotation: row.open ? 90 : 0
          Behavior on rotation { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        }

        Column {
          id: nameBlock
          x: chevron.x + chevron.width + view.sp2
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width - x - Model.USAGE_MEMORY_COLUMN_WIDTH - Model.USAGE_CPU_COLUMN_WIDTH - Model.USAGE_ACTION_COLUMN_WIDTH
          spacing: 1
          Text {
            width: parent.width
            text: row.prog ? row.prog.name : ""
            color: view.tokens.text
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsBody
            font.weight: Font.DemiBold
            wrapMode: Text.WordWrap
            maximumLineCount: 2
          }
          Text {
            width: parent.width
            text: row.prog ? Model.usageProcessCountText(row.prog.processCount) : ""
            color: view.textSecondary
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsLabel
          }
        }

        // Memory cell
        Column {
          x: parent.width - Model.USAGE_MEMORY_COLUMN_WIDTH - Model.USAGE_CPU_COLUMN_WIDTH - Model.USAGE_ACTION_COLUMN_WIDTH
          width: Model.USAGE_MEMORY_COLUMN_WIDTH - view.sp2
          anchors.verticalCenter: parent.verticalCenter
          spacing: view.sp1
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignRight
            text: row.prog ? Model.formatUsageBytes(row.prog.memoryBytes, row.prog.estimated) : ""
            color: row.sortedByMemory ? view.tokens.text : view.textSecondary
            font.family: view.monoFont
            font.pixelSize: view.fsBody
            font.bold: row.sortedByMemory
          }
          Rectangle {
            width: parent.width
            height: Math.max(2, Style.space(4))
            radius: height / 2
            color: view.tokens.alpha(view.tokens.text, 0.14)
            Rectangle {
              anchors.right: parent.right
              height: parent.height
              radius: height / 2
              width: row.prog ? Math.max(2, parent.width * Model.usageBarPercent(row.prog.memoryBytes, view.maxima.memory) / 100.0) : 0
              color: row.sortedByMemory ? view.tokens.text : view.textSecondary
            }
          }
        }

        // CPU cell
        Column {
          x: parent.width - Model.USAGE_CPU_COLUMN_WIDTH - Model.USAGE_ACTION_COLUMN_WIDTH
          width: Model.USAGE_CPU_COLUMN_WIDTH - view.sp2
          anchors.verticalCenter: parent.verticalCenter
          spacing: view.sp1
          Skeleton {
            visible: view.measuring
            anchors.right: parent.right
            width: Style.space(44)
            height: view.fsBody
          }
          Text {
            visible: !view.measuring
            width: parent.width
            horizontalAlignment: Text.AlignRight
            text: row.prog ? Model.formatUsageCpu(row.prog.cpuPercent) : ""
            color: row.sortedByCpu ? view.tokens.text : view.textSecondary
            font.family: view.monoFont
            font.pixelSize: view.fsBody
            font.bold: row.sortedByCpu
          }
          Rectangle {
            visible: !view.measuring
            width: parent.width
            height: Math.max(2, Style.space(4))
            radius: height / 2
            color: view.tokens.alpha(view.tokens.text, 0.14)
            Rectangle {
              anchors.right: parent.right
              height: parent.height
              radius: height / 2
              width: row.prog && row.prog.cpuPercent !== null
                ? Math.max(2, parent.width * Model.usageBarPercent(row.prog.cpuPercent, view.maxima.cpu) / 100.0) : 0
              visible: row.prog !== null && row.prog.cpuPercent !== null && row.prog.cpuPercent > 0
              color: row.sortedByCpu ? view.tokens.text : view.textSecondary
            }
          }
        }

        // Group action cell ("Close" button in idle; expands inline below head when active)
        Item {
          z: 2
          x: parent.width - Model.USAGE_ACTION_COLUMN_WIDTH
          width: Model.USAGE_ACTION_COLUMN_WIDTH
          height: parent.height
          TerminateTrigger {
            id: groupCloseBtn
            readonly property bool isProtected: row.prog ? Model.isUsageProgramProtected(row.prog) : false
            visible: row.groupSpec.phase === "idle"
            disabled: isProtected
            tip: isProtected ? I18n.t("Protected: closing this would end your desktop session.") : ""
            anchors.right: parent.right
            anchors.rightMargin: view.sp1
            anchors.verticalCenter: parent.verticalCenter
            label: row.groupSpec.buttonLabel
            accessibleName: isProtected ? (row.groupSpec.accessibleName + ". " + tip) : row.groupSpec.accessibleName
            onActivated: if (row.prog) view.terminatePressed(
              row.groupTargetId,
              Model.usageTargetsForProgram(row.prog),
              row.prog.memoryBytes,
              row.prog.estimated
            )
          }
        }
      }

      // Swallow clicks inside the expanded area / inline bar so they never leak to the background cancel area
      MouseArea {
        z: -1
        x: 0
        y: head.height
        width: parent.width
        height: Math.max(0, parent.height - head.height)
        acceptedButtons: Qt.LeftButton
        onClicked: function(mouse) { mouse.accepted = true }
      }

      // Inline confirmation / pending / Force quit / error bar for the group
      TerminateBar {
        id: groupTerminateBar
        x: view.sp3 + 12
        y: head.height
        maxWidth: parent.width - x - view.sp2
        spec: row.groupSpec
        onVisibleChanged: if (visible) Qt.callLater(function() { list.positionViewAtIndex(row.index, ListView.Contain) })
        onActivated: {
          if (row.groupSpec.phase === "done") { view.terminateDismissed(row.groupTargetId); return }
          if (row.prog) view.terminatePressed(
            row.groupTargetId,
            Model.usageTargetsForProgram(row.prog),
            row.prog.memoryBytes,
            row.prog.estimated
          )
        }
        onStopServicePressed: view.stopServicePressed(row.groupTargetId)
        onStartServicePressed: view.startServicePressed(row.groupTargetId)
        onCancelled: {
          if (row.groupSpec.phase === "error" || row.groupSpec.phase === "forcePrompt" || row.groupSpec.phase === "done") view.terminateDismissed(row.groupTargetId)
          else view.terminateCancelled(row.groupTargetId)
        }
      }

      // Expanded detail: file name, the biggest processes (each with Close), the ID legend.
      Column {
        id: detailColumn
        visible: row.open
        x: view.sp3 + 12
        y: head.height + (groupTerminateBar.visible ? groupTerminateBar.implicitHeight + view.sp1 : 0)
        width: parent.width - x - view.sp2
        spacing: view.sp2

        Text {
          width: parent.width
          textFormat: Text.StyledText
          text: row.prog ? I18n.t("Program file: %s · squeezed into compressed memory: %s (not counted in Memory)",
            ["<b>" + row.prog.exe.replace(/&/g, "&amp;").replace(/</g, "&lt;") + "</b>",
             "<b>" + Model.formatUsageBytes(row.prog.swappedBytes) + "</b>"]) : ""
          color: view.textSecondary
          font.family: view.tokens.fontFamily
          font.pixelSize: view.fsLabel
          wrapMode: Text.WordWrap
        }

        Text {
          visible: row.prog !== null && Model.isUsageProgramProtected(row.prog)
          width: parent.width
          text: I18n.t("Protected: closing this would end your desktop session.")
          color: view.warning
          font.family: view.tokens.fontFamily
          font.pixelSize: view.fsLabel
          wrapMode: Text.WordWrap
        }

        // Process table: PROCESS | MEMORY | CPU | ID | ACTION
        Column {
          id: procTable
          width: parent.width
          spacing: view.sp1

          readonly property real actionWidth: Model.USAGE_ACTION_COLUMN_WIDTH
          readonly property real idWidth: Model.USAGE_PROC_ID_COLUMN_WIDTH
          readonly property real memWidth: Model.USAGE_PROC_MEMORY_COLUMN_WIDTH
          readonly property real cpuWidth: Model.USAGE_PROC_CPU_COLUMN_WIDTH
          readonly property real colGap: Model.USAGE_PROC_COLUMN_GAP

          Row {
            width: parent.width
            spacing: procTable.colGap
            Text {
              width: Math.max(40, parent.width - procTable.memWidth - procTable.cpuWidth - procTable.idWidth - procTable.actionWidth - procTable.colGap * 4)
              text: I18n.t("Process").toUpperCase()
              color: view.textSecondary
              font.family: view.tokens.fontFamily
              font.pixelSize: view.fsLabel
              font.bold: true
              font.letterSpacing: view.fsLabel * 0.06
            }
            Text {
              width: procTable.memWidth
              horizontalAlignment: Text.AlignRight
              text: I18n.t("Memory").toUpperCase()
              color: view.textSecondary
              font.family: view.tokens.fontFamily
              font.pixelSize: view.fsLabel
              font.bold: true
              font.letterSpacing: view.fsLabel * 0.06
            }
            Text {
              width: procTable.cpuWidth
              horizontalAlignment: Text.AlignRight
              text: I18n.t("CPU").toUpperCase()
              color: view.textSecondary
              font.family: view.tokens.fontFamily
              font.pixelSize: view.fsLabel
              font.bold: true
              font.letterSpacing: view.fsLabel * 0.06
            }
            Text {
              width: procTable.idWidth
              horizontalAlignment: Text.AlignRight
              text: I18n.t("ID")
              color: view.textSecondary
              font.family: view.tokens.fontFamily
              font.pixelSize: view.fsLabel
              font.bold: true
              font.letterSpacing: view.fsLabel * 0.06
              Tip { text: I18n.t("Process ID: the number the system uses to identify a running process") }
            }
            Item {
              width: procTable.actionWidth
              height: 1
            }
          }

          ListModel {
            id: procListModel
          }

          readonly property var detailShownByTargetId: {
            var map = {}
            var list = row.detail && row.detail.shown ? row.detail.shown : []
            for (var i = 0; i < list.length; i++) {
              var pr = list[i]
              map[Model.usageProcessTargetId(pr.pid, pr.startTicks)] = pr
            }
            return map
          }

          function syncProcModel() {
            var shown = row.detail && row.detail.shown ? row.detail.shown : []
            var desired = {}
            var ids = []
            for (var i = 0; i < shown.length; i++) {
              var tid = Model.usageProcessTargetId(shown[i].pid, shown[i].startTicks)
              desired[tid] = true
              ids.push(tid)
            }
            for (var r = procListModel.count - 1; r >= 0; r--) {
              if (!desired[procListModel.get(r).targetId]) procListModel.remove(r, 1)
            }
            for (var idx = 0; idx < ids.length; idx++) {
              var id = ids[idx]
              var foundAt = -1
              for (var j = idx; j < procListModel.count; j++) {
                if (procListModel.get(j).targetId === id) { foundAt = j; break }
              }
              if (foundAt === -1) {
                procListModel.insert(idx, { targetId: id })
              } else if (foundAt !== idx) {
                procListModel.move(foundAt, idx, 1)
              }
            }
          }

          Connections {
            target: row
            function onDetailChanged() { procTable.syncProcModel() }
            function onOpenChanged() { procTable.syncProcModel() }
          }
          Component.onCompleted: syncProcModel()

          Repeater {
            model: procListModel
            Column {
              id: procItem
              required property string targetId
              readonly property var modelData: procTable.detailShownByTargetId[targetId] || null
              readonly property string procTargetId: targetId
              readonly property var procEntry: Model.usageTerminateEntry(view.terminateState, procTargetId)
              readonly property var procSpec: Model.usageTerminateDisplay(
                procEntry,
                1,
                modelData ? modelData.memoryBytes : 0,
                modelData ? modelData.label : "",
                I18n.detectLocale()
              )
              visible: modelData !== null
              width: procTable.width
              spacing: view.sp1

              Row {
                width: procTable.width
                spacing: procTable.colGap
                Text {
                  width: Math.max(40, parent.width - procTable.memWidth - procTable.cpuWidth - procTable.idWidth - procTable.actionWidth - procTable.colGap * 4)
                  anchors.verticalCenter: parent.verticalCenter
                  text: procItem.modelData ? procItem.modelData.label : ""
                  color: view.tokens.text
                  font.family: view.tokens.fontFamily
                  font.pixelSize: view.fsBody
                  wrapMode: Text.WordWrap
                  maximumLineCount: 2
                  elide: Text.ElideRight
                }
                Text {
                  width: procTable.memWidth
                  anchors.verticalCenter: parent.verticalCenter
                  horizontalAlignment: Text.AlignRight
                  text: procItem.modelData ? Model.formatUsageBytes(procItem.modelData.memoryBytes, procItem.modelData.estimated) : ""
                  color: view.textSecondary
                  font.family: view.monoFont
                  font.pixelSize: view.fsLabel
                }
                Text {
                  width: procTable.cpuWidth
                  anchors.verticalCenter: parent.verticalCenter
                  horizontalAlignment: Text.AlignRight
                  text: view.measuring ? "…" : (procItem.modelData ? Model.formatUsageCpu(procItem.modelData.cpuPercent) : "")
                  color: view.textSecondary
                  font.family: view.monoFont
                  font.pixelSize: view.fsLabel
                }
                Text {
                  width: procTable.idWidth
                  anchors.verticalCenter: parent.verticalCenter
                  horizontalAlignment: Text.AlignRight
                  text: procItem.modelData ? procItem.modelData.pid : ""
                  color: view.textSecondary
                  font.family: view.monoFont
                  font.pixelSize: view.fsLabel
                }
                Item {
                  width: procTable.actionWidth
                  height: procCloseBtn.height
                  anchors.verticalCenter: parent.verticalCenter
                  TerminateTrigger {
                    id: procCloseBtn
                    readonly property bool isProtected: procItem.modelData ? Model.isUsageProcessProtected(procItem.modelData) : false
                    visible: procItem.procSpec.phase === "idle"
                    disabled: isProtected
                    tip: isProtected ? I18n.t("Protected: closing this would end your desktop session.") : ""
                    anchors.right: parent.right
                    label: procItem.procSpec.buttonLabel
                    accessibleName: isProtected ? (procItem.procSpec.accessibleName + ". " + tip) : procItem.procSpec.accessibleName
                    onActivated: if (procItem.modelData) view.terminatePressed(
                      procItem.procTargetId,
                      [{
                        pid: procItem.modelData.pid,
                        startTicks: procItem.modelData.startTicks,
                        exe: procItem.modelData.exe || (row.prog ? row.prog.exe : ""),
                        comm: procItem.modelData.comm || "",
                        unit: procItem.modelData.unit || ""
                      }],
                      procItem.modelData.memoryBytes,
                      procItem.modelData.estimated
                    )
                  }
                }
              }

              TerminateBar {
                maxWidth: procTable.width
                spec: procItem.procSpec
                onVisibleChanged: if (visible) Qt.callLater(function() { list.positionViewAtIndex(row.index, ListView.Contain) })
                onActivated: {
                  if (procItem.procSpec.phase === "done") { view.terminateDismissed(procItem.procTargetId); return }
                  if (procItem.modelData) view.terminatePressed(
                    procItem.procTargetId,
                    [{
                      pid: procItem.modelData.pid,
                      startTicks: procItem.modelData.startTicks,
                      exe: procItem.modelData.exe || (row.prog ? row.prog.exe : ""),
                      comm: procItem.modelData.comm || "",
                      unit: procItem.modelData.unit || ""
                    }],
                    procItem.modelData.memoryBytes,
                    procItem.modelData.estimated
                  )
                }
                onStopServicePressed: view.stopServicePressed(procItem.procTargetId)
                onStartServicePressed: view.startServicePressed(procItem.procTargetId)
                onCancelled: {
                  if (procItem.procSpec.phase === "error" || procItem.procSpec.phase === "forcePrompt" || procItem.procSpec.phase === "done") view.terminateDismissed(procItem.procTargetId)
                  else view.terminateCancelled(procItem.procTargetId)
                }
              }
            }
          }

          Text {
            visible: row.detail !== null && row.detail.moreCount > 0
            width: parent.width
            text: row.detail ? I18n.tn(row.detail.moreCount, "+%d more small process (%s together)",
              "+%d more small processes (%s together)", [row.detail.moreCount, Model.formatUsageBytes(row.detail.moreBytes)]) : ""
            color: view.textSecondary
            font.family: view.tokens.fontFamily
            font.pixelSize: view.fsLabel
          }
        }

        Text {
          width: parent.width
          text: I18n.t("ID is the number the system gives each running process (PID). Handy if you want to look it up in a terminal.")
          color: view.textSecondary
          font.family: view.tokens.fontFamily
          font.pixelSize: view.fsLabel
          wrapMode: Text.WordWrap
        }
      }
    }
  }

  // ===========================================================================
  // Empty and error blocks (replace the table)
  // ===========================================================================
  Item {
    id: stateBox
    visible: !view.tableShown
    anchors.top: topColumn.bottom
    anchors.topMargin: view.sp3
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: view.pad
    anchors.rightMargin: view.pad
    implicitHeight: visible ? stateContent.implicitHeight + view.sp3 * 2 : 0
    height: implicitHeight

    readonly property bool isError: view.viewState === "error"

    Rectangle {
      anchors.fill: parent
      radius: Style.space(8)
      color: stateBox.isError ? view.tokens.alpha(view.tokens.dangerBase, 0.10) : view.tokens.alpha(view.tokens.text, 0.03)
      border.color: stateBox.isError ? view.tokens.alpha(view.tokens.dangerBase, 0.35) : view.tokens.outline
      border.width: 1
    }

    Column {
      id: stateContent
      x: view.sp3
      y: view.sp3
      width: parent.width - view.sp3 * 2
      spacing: view.sp2
      Accessible.role: stateBox.isError ? Accessible.AlertMessage : Accessible.StaticText
      Accessible.name: stateTitle.text

      UIcon {
        anchors.horizontalCenter: parent.horizontalCenter
        size: 28
        name: stateBox.isError ? "dialog-error-symbolic" : "dialog-information-symbolic"
        tint: stateBox.isError ? view.tokens.dangerBase : view.textSecondary
      }
      Text {
        id: stateTitle
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: stateBox.isError ? I18n.t("Couldn't read what is running") : I18n.t("No program details available")
        color: stateBox.isError ? view.tokens.dangerText : view.tokens.text
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsBody + 1
        font.bold: true
        wrapMode: Text.WordWrap
      }
      Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: stateBox.isError
          ? view.errorInfo.reason + " " + I18n.t("Nothing was changed on your computer.")
          : I18n.t("The system answered, but did not share any information about running programs. The totals above are still correct.")
        color: view.textSecondary
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsBody
        wrapMode: Text.WordWrap
      }
      Text {
        visible: stateBox.isError
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: view.errorInfo.technical
        color: view.textSecondary
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        wrapMode: Text.WordWrap
      }
      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: view.sp2
        ActionButton {
          iconName: "refresh-symbolic"
          label: I18n.t("Try again")
          onActivated: view.retryRequested()
        }
        ActionButton {
          ghost: true
          iconName: "terminal-symbolic"
          label: I18n.t("Open in terminal (top)")
          onActivated: { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.terminalRequested() }
        }
      }
    }
  }

  // ===========================================================================
  // Footer (fixed): scale note, status line, terminal fallback
  // ===========================================================================
  Column {
    id: footerColumn
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.margins: view.pad
    spacing: view.sp2
    visible: view.tableShown

    Divider { width: parent.width }

    Text {
      id: footNote
      visible: !view.compact && !view.loading
      width: parent.width
      text: I18n.t("Shared memory is split fairly between programs, so nothing is counted twice. Bars compare programs with each other.")
        + (view.summary && view.summary.anyEstimated ? " " + I18n.t("~ means an estimate.") : "")
      color: view.textSecondary
      font.family: view.tokens.fontFamily
      font.pixelSize: view.fsLabel
      wrapMode: Text.WordWrap
    }

    Item {
      width: parent.width
      height: Math.max(statusText.implicitHeight, terminalButton.height)

      Text {
        id: statusText
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - terminalButton.width - view.sp2
        text: view.footerText
        color: view.textSecondary
        font.family: view.tokens.fontFamily
        font.pixelSize: view.fsLabel
        wrapMode: Text.WordWrap
        Accessible.role: Accessible.StaticText
        Accessible.name: text
      }

      ActionButton {
        id: terminalButton
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        ghost: true
        iconName: "terminal-symbolic"
        label: I18n.t("Open in terminal (top)")
        tip: I18n.t("Open this list in a terminal")
        onActivated: { if (view.hasConfirmTerminate) view.terminateCancelled(""); view.terminalRequested() }
      }
    }
  }
}
