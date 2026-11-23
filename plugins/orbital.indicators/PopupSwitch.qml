import QtQuick
import qs.Commons

// The card's on/off switch. "On" is said four ways, never by colour alone: the
// track is filled, the knob is at the right, a check mark sits in the knob and
// (outside this item) the row sits under "On now". Off is an outline with the
// knob on the left. While `busy` the knob shows a spinner instead of the mark.
// Purely visual: the row owns the click.
Item {
  id: root

  required property var tokens
  property bool checked: false
  property bool busy: false
  // The row is pressed: the knob stretches a little.
  property bool pressedLook: false

  readonly property int borderWidth: Math.max(1, Style.space(2))
  readonly property int knobGap: Math.max(2, Math.round(tokens.sp1 / 2))
  readonly property int knobSize: Math.max(1, height - 2 * (borderWidth + knobGap))
  readonly property int knobWidth: knobSize + (pressedLook ? tokens.stretch : 0)
  readonly property int markSize: Math.max(8, knobSize - 2)

  implicitWidth: tokens.switchWidth
  implicitHeight: tokens.switchHeight

  Rectangle {
    id: track
    anchors.fill: parent
    radius: height / 2
    color: root.checked ? root.tokens.accent : "transparent"
    border.width: root.borderWidth
    border.color: root.checked ? root.tokens.accent : root.tokens.textSecondary
    opacity: root.busy ? 0.8 : 1
    Behavior on color { ColorAnimation { duration: Style.duration(root.tokens.tintMs) } }
    Behavior on border.color { ColorAnimation { duration: Style.duration(root.tokens.tintMs) } }
  }

  Rectangle {
    id: knob
    width: root.knobWidth
    height: root.knobSize
    radius: height / 2
    anchors.verticalCenter: parent.verticalCenter
    x: root.checked ? root.width - root.borderWidth - root.knobGap - width : root.borderWidth + root.knobGap
    color: root.checked ? root.tokens.cardSolid : root.tokens.textSecondary
    Behavior on x {
      NumberAnimation {
        duration: Style.duration(root.tokens.switchMs)
        easing.type: Easing.Bezier
        easing.bezierCurve: Style.easeOut
      }
    }
    Behavior on width { NumberAnimation { duration: Style.duration(root.tokens.hoverMs) } }
    Behavior on color { ColorAnimation { duration: Style.duration(root.tokens.tintMs) } }

    Text {
      anchors.centerIn: parent
      visible: root.checked && !root.busy
      textFormat: Text.PlainText
      text: root.tokens.glyphCheck
      color: root.tokens.accent
      font.family: root.tokens.fontFamily
      font.pixelSize: root.markSize
      font.bold: true
    }

    Spinner {
      anchors.centerIn: parent
      visible: root.busy
      tokens: root.tokens
      size: root.markSize
      color: root.checked ? root.tokens.accent : root.tokens.cardSolid
    }
  }
}
