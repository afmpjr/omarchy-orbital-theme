import QtQuick
import qs.Commons
import "IndicatorsModel.js" as Model

// One row of the indicators card: icon tile, name + plain-language description,
// and the control that matches what a click does (switch, button, or nothing for a
// status). The whole row is the click target; the control is the visual cue.
// Everything it shows comes from `host.rowMap[rowId]` (a row of the model) and the
// card's tokens; it keeps its identity while the data changes.
Item {
  id: rowRoot

  required property var host
  required property string rowId

  readonly property var tokens: host.tokens
  readonly property var row: host.rowMap[rowId] || ({})

  readonly property bool isSwitch: row.kind === Model.KIND_SWITCH
  readonly property bool isAction: row.kind === Model.KIND_ACTION
  readonly property bool isStatus: row.kind === Model.KIND_STATUS
  readonly property bool loading: row.known === false
  readonly property bool unavailable: row.known === true && row.available === false
  readonly property bool hasError: (row.error || "") !== ""
  readonly property bool urgent: row.urgent === true
  readonly property bool marked: urgent || hasError
  readonly property bool interactive: row.actionable === true && row.busy !== true
  readonly property bool hovered: rowMouse.containsMouse && interactive
  readonly property bool pressedNow: rowMouse.pressed && interactive
  readonly property bool focused: host.keyboardActive && host.focusId === rowId
  readonly property bool showSetup: row.hasSetup === true && row.known === true && !hasError
  readonly property bool showHint: unavailable && (row.hint || "") !== "" && !hasError
  readonly property bool showCopy: unavailable && (row.hint || "") !== ""
  readonly property bool hasControl: loading || showCopy || (!unavailable && (isSwitch || isAction))

  readonly property int textLeft: tokens.sp3 + tokens.tile + tokens.sp3
  readonly property int controlRoom: hasControl ? ctl.width + tokens.sp3 : 0
  readonly property int textWidth: Math.max(0, width - textLeft - controlRoom - tokens.sp3)

  // For the harness: whether this row shows everything it should (the name in at
  // most two lines, never cut; the description not cut).
  readonly property int nameLines: nameText.lineCount
  readonly property bool fits: nameText.lineCount <= 2 && !(descText.visible && descText.truncated)

  width: parent ? parent.width : 0
  implicitHeight: Math.max(tokens.rowMin, textCol.implicitHeight + 2 * tokens.sp2, hasControl ? ctl.height + 2 * tokens.sp2 : 0)
  height: implicitHeight

  Accessible.role: isSwitch && !unavailable && !loading
    ? (Accessible.Switch !== undefined ? Accessible.Switch : Accessible.CheckBox)
    : isStatus || loading ? Accessible.Grouping : Accessible.Button
  Accessible.name: Model.accessibleName(row)
  Accessible.description: row.description || ""
  Accessible.checkable: isSwitch && !unavailable && !loading
  Accessible.checked: row.checked === true
  Accessible.focusable: true
  Accessible.focused: focused
  Accessible.onPressAction: if (interactive) host.rowClicked(rowId)

  Component.onCompleted: host.rowItems[rowId] = rowRoot
  Component.onDestruction: if (host.rowItems[rowId] === rowRoot) delete host.rowItems[rowId]

  // --- surfaces ---------------------------------------------------------------------
  Rectangle {
    anchors.fill: parent
    radius: tokens.rowRadius
    color: rowRoot.pressedNow ? tokens.pressed
      : rowRoot.hovered ? tokens.hover
      : row.active === true ? tokens.elevated : "transparent"
    Behavior on color { ColorAnimation { duration: Style.duration(tokens.hoverMs) } }
  }

  // A risk (passwordless access on, someone connected) or a failure: tint + stripe.
  Rectangle {
    anchors.fill: parent
    radius: tokens.rowRadius
    visible: rowRoot.marked
    color: tokens.urgentTint
  }

  Rectangle {
    visible: rowRoot.marked
    x: 0
    y: tokens.sp2
    width: tokens.stripeWidth
    height: parent.height - 2 * tokens.sp2
    radius: width / 2
    color: tokens.urgent
  }

  // The keyboard focus ring sits inside the row, so the list never clips it.
  Rectangle {
    anchors.fill: parent
    radius: tokens.rowRadius
    color: "transparent"
    border.width: rowRoot.focused ? tokens.ringWidth : 0
    border.color: tokens.accent
  }

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: rowRoot.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
    onEntered: host.pointerEntered(rowRoot.rowId)
    onExited: host.pointerExited(rowRoot.rowId)
    onClicked: if (rowRoot.interactive) host.rowClicked(rowRoot.rowId)
  }

  // --- icon tile ----------------------------------------------------------------------
  Rectangle {
    id: tile
    x: tokens.sp3
    anchors.verticalCenter: parent.verticalCenter
    width: tokens.tile
    height: tokens.tile
    radius: tokens.controlRadius
    color: rowRoot.urgent ? tokens.urgentTintStrong : row.active === true ? tokens.accentTint : "transparent"
    border.width: row.active === true ? 0 : tokens.outlineWidth
    border.color: tokens.outline

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: row.icon || ""
      color: rowRoot.urgent ? tokens.urgent : row.active === true ? tokens.accent : tokens.textSecondary
      font.family: tokens.fontFamily
      font.pixelSize: tokens.fontIcon
    }
  }

  // --- text -----------------------------------------------------------------------------
  Column {
    id: textCol
    x: rowRoot.textLeft
    width: rowRoot.textWidth
    anchors.verticalCenter: parent.verticalCenter
    spacing: 1

    Flow {
      id: nameFlow
      width: parent.width
      spacing: tokens.sp1

      Text {
        id: warnGlyph
        visible: rowRoot.urgent
        textFormat: Text.PlainText
        text: tokens.glyphAlert
        color: tokens.urgent
        font.family: tokens.fontFamily
        font.pixelSize: tokens.fontName
      }

      // The name always shows in full, wrapping onto a second line when it must.
      Text {
        id: nameText
        width: Math.min(nameMetrics.advanceWidth + 1, nameFlow.width - (warnGlyph.visible ? warnGlyph.implicitWidth + nameFlow.spacing : 0))
        textFormat: Text.PlainText
        text: row.label || ""
        wrapMode: Text.Wrap
        color: tokens.text
        font.family: tokens.fontFamily
        font.pixelSize: tokens.fontName
        font.weight: row.active === true ? Font.Bold : Font.Medium

        TextMetrics {
          id: nameMetrics
          font.family: tokens.fontFamily
          font.pixelSize: tokens.fontName
          font.weight: nameText.font.weight
          text: row.label || ""
        }
      }

      Rectangle {
        id: statusTag
        visible: rowRoot.isStatus
        height: Math.ceil(tokens.fontLabel * 1.6)
        width: tagText.implicitWidth + 2 * tokens.sp2
        radius: height / 2
        color: "transparent"
        border.width: tokens.outlineWidth
        border.color: rowRoot.urgent ? tokens.urgent : tokens.outline

        Text {
          id: tagText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: Model.STATUS_ONLY_TEXT
          color: rowRoot.urgent ? tokens.urgentText : tokens.textSecondary
          font.family: tokens.fontFamily
          font.pixelSize: tokens.fontLabel
          font.bold: true
          font.capitalization: Font.AllUppercase
          font.letterSpacing: tokens.labelLetterSpacing
        }
      }
    }

    Text {
      id: descText
      width: parent.width
      visible: !rowRoot.hasError && !rowRoot.loading
      textFormat: Text.PlainText
      text: row.description || ""
      wrapMode: Text.Wrap
      maximumLineCount: 2
      elide: Text.ElideRight
      color: row.active === true ? tokens.text : tokens.textSecondary
      font.family: tokens.fontFamily
      font.pixelSize: tokens.fontBody
    }

    // "Checking…": a quiet placeholder where the description will be.
    Rectangle {
      id: skeleton
      visible: rowRoot.loading
      width: parent.width * 0.7
      height: Math.ceil(tokens.fontBody * 1.1)
      radius: tokens.sp1
      color: tokens.outline
      SequentialAnimation on opacity {
        loops: Animation.Infinite
        running: rowRoot.loading && Style.duration(700) > 0
        NumberAnimation { from: 1; to: 0.45; duration: Style.duration(700) }
        NumberAnimation { from: 0.45; to: 1; duration: Style.duration(700) }
      }
    }

    // A failure replaces the description with its cause and the way out.
    Row {
      id: errorLine
      width: parent.width
      visible: rowRoot.hasError
      spacing: tokens.sp1

      Text {
        id: errorGlyph
        textFormat: Text.PlainText
        text: tokens.glyphAlert
        color: tokens.urgent
        font.family: tokens.fontFamily
        font.pixelSize: tokens.fontBody
      }

      Text {
        width: errorLine.width - errorGlyph.implicitWidth - errorLine.spacing
        textFormat: Text.PlainText
        text: row.error || ""
        wrapMode: Text.Wrap
        color: tokens.urgentText
        font.family: tokens.fontFamily
        font.pixelSize: tokens.fontBody
      }
    }

    Flow {
      id: errorActions
      width: parent.width
      visible: rowRoot.hasError
      spacing: tokens.sp2

      ActionButton {
        tokens: rowRoot.tokens
        compact: true
        clickable: true
        label: "Try again"
        accessibleName: "Try again, " + (row.label || "")
        onClicked: host.retryRow(rowRoot.rowId)
      }

      ActionButton {
        tokens: rowRoot.tokens
        compact: true
        clickable: true
        ghost: true
        label: "Dismiss"
        labelColor: tokens.textSecondary
        accessibleName: "Dismiss error, " + (row.label || "")
        onClicked: host.dismissError(rowRoot.rowId)
      }
    }

    // What to run when the indicator cannot work yet.
    Flow {
      id: hintFlow
      width: parent.width
      visible: rowRoot.showHint
      spacing: tokens.sp1

      Text {
        id: runWord
        textFormat: Text.PlainText
        text: "Run"
        color: tokens.textSecondary
        font.family: tokens.fontFamily
        font.pixelSize: tokens.fontBody
      }

      Rectangle {
        width: Math.min(Math.ceil(hintMetrics.advanceWidth) + 2 * tokens.sp1 + 2 * tokens.outlineWidth + 1, hintFlow.width)
        height: hintText.contentHeight + tokens.sp1
        radius: tokens.sp1
        color: tokens.elevated
        border.width: tokens.outlineWidth
        border.color: tokens.outline

        Text {
          id: hintText
          anchors.fill: parent
          anchors.margins: tokens.sp1 / 2 + tokens.outlineWidth
          anchors.leftMargin: tokens.sp1
          anchors.rightMargin: tokens.sp1
          textFormat: Text.PlainText
          text: row.hint || ""
          wrapMode: Text.WrapAtWordBoundaryOrAnywhere
          color: tokens.text
          font.family: tokens.fontFamily
          font.pixelSize: tokens.fontBody
        }

        TextMetrics {
          id: hintMetrics
          font.family: tokens.fontFamily
          font.pixelSize: tokens.fontBody
          text: row.hint || ""
        }
      }
    }

    // One-step fix: "Start voice service" → "Confirm: starts a background service".
    ActionButton {
      visible: rowRoot.showSetup
      tokens: rowRoot.tokens
      clickable: true
      emphasis: row.setupPhase === "confirm"
      busy: row.setupPhase === "running"
      label: row.setupLabel || ""
      maxWidth: textCol.width
      accessibleName: row.setupLabel || ""
      onClicked: host.beginSetup(rowRoot.rowId)
    }
  }

  // --- control -----------------------------------------------------------------------------
  Item {
    id: ctl
    visible: rowRoot.hasControl
    anchors.right: parent.right
    anchors.rightMargin: tokens.sp3
    anchors.verticalCenter: parent.verticalCenter
    width: rowRoot.hasControl ? Math.max(tokens.switchWidth, copyButton.visible ? copyButton.implicitWidth : actionButton.visible ? actionButton.implicitWidth : tokens.switchWidth) : 0
    height: Math.max(tokens.switchHeight, copyButton.visible ? copyButton.implicitHeight : actionButton.visible ? actionButton.implicitHeight : 0)

    Rectangle {
      visible: rowRoot.loading
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      width: tokens.switchWidth
      height: tokens.switchHeight
      radius: height / 2
      color: tokens.outline
      opacity: skeleton.opacity
    }

    PopupSwitch {
      visible: !rowRoot.loading && !rowRoot.unavailable && rowRoot.isSwitch
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      tokens: rowRoot.tokens
      checked: row.checked === true
      busy: row.spinner === true
      pressedLook: rowRoot.pressedNow
    }

    ActionButton {
      id: actionButton
      visible: !rowRoot.loading && !rowRoot.unavailable && rowRoot.isAction
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      tokens: rowRoot.tokens
      label: row.actionLabel || ""
      busy: row.spinner === true
      rowHovered: rowRoot.hovered
      rowOn: row.active === true
    }

    ActionButton {
      id: copyButton
      visible: rowRoot.showCopy
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      tokens: rowRoot.tokens
      clickable: true
      glyph: tokens.glyphCopy
      label: host.copiedId === rowRoot.rowId ? "Copied" : "Copy"
      accessibleName: "Copy command, " + (row.label || "")
      rowHovered: rowRoot.hovered
      onClicked: host.copyHint(rowRoot.rowId)
    }
  }
}
