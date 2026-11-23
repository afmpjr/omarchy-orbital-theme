import QtQuick
import qs.Commons

// A labelled button for the card: the control of an "action" row (Start…, Stop,
// View), the Copy button, the one-step "Start voice service" button and the small
// "Try again" / "Dismiss" buttons. By default it is only the look of a control and
// the row owns the click; set `clickable` to give it its own click.
Item {
  id: root

  required property var tokens
  property string label: ""
  property string glyph: ""
  property bool busy: false
  // Smaller, for use inside a row's text column.
  property bool compact: false
  // Quiet: no outline and no fill (Dismiss).
  property bool ghost: false
  property bool clickable: false
  // Asks for attention (the confirmation step): an accent outline.
  property bool emphasis: false
  // The row this button belongs to is hovered / on / pressed.
  property bool rowHovered: false
  property bool rowOn: false
  property color labelColor: tokens.text
  // Longest the button may be; the label wraps beyond it.
  property real maxWidth: 100000
  property string accessibleName: label

  signal clicked()

  readonly property bool hot: clickable ? mouse.containsMouse : rowHovered
  readonly property int padX: compact ? tokens.sp2 : tokens.sp3
  // +2: the measured advance can be a pixel short of what the Text lays out, which would wrap the last letter.
  readonly property int unwrappedWidth: Math.ceil(measure.advanceWidth) + 2
  readonly property int contentLeading: (busy ? spinner.width + tokens.sp1 : 0) + (glyph !== "" ? glyphText.implicitWidth + tokens.sp1 : 0)
  readonly property int minWidth: compact ? 0 : tokens.switchWidth
  readonly property int wanted: contentLeading + unwrappedWidth + 2 * padX
  readonly property int fixedHeight: compact ? tokens.miniHeight : tokens.buttonHeight

  implicitWidth: Math.max(minWidth, Math.min(wanted, maxWidth))
  implicitHeight: Math.max(fixedHeight, labelText.contentHeight + 2 * tokens.sp1)

  Accessible.role: Accessible.Button
  Accessible.name: root.accessibleName
  Accessible.onPressAction: if (root.clickable) root.clicked()

  TextMetrics {
    id: measure
    font.family: root.tokens.fontFamily
    font.pixelSize: root.tokens.fontBody
    font.weight: Font.DemiBold
    text: root.label
  }

  Rectangle {
    anchors.fill: parent
    radius: root.tokens.controlRadius
    color: root.ghost ? (root.hot ? root.tokens.hover : "transparent")
      : mouse.pressed && root.clickable ? root.tokens.pressed
      : root.hot ? root.tokens.pressed
      : root.rowOn ? root.tokens.hover : root.tokens.elevated
    border.width: root.ghost ? 0 : (root.emphasis ? root.tokens.ringWidth : root.tokens.outlineWidth)
    border.color: root.emphasis ? root.tokens.accent : root.tokens.outline
    Behavior on color { ColorAnimation { duration: Style.duration(root.tokens.hoverMs) } }
  }

  // Spinner, glyph and label sit side by side, centred as a group; the label wraps
  // when the button is capped by `maxWidth`. Positions come from the button's own
  // width, never from the children's, so nothing depends on itself.
  readonly property int textRoom: Math.max(0, width - 2 * padX - contentLeading)
  readonly property int textWidth: Math.min(unwrappedWidth, textRoom)
  readonly property real groupLeft: Math.max(padX, (width - (contentLeading + textWidth)) / 2)

  Spinner {
    id: spinner
    visible: root.busy
    tokens: root.tokens
    size: root.tokens.fontBody
    color: root.labelColor
    x: root.groupLeft
    anchors.verticalCenter: parent.verticalCenter
  }

  Text {
    id: glyphText
    visible: root.glyph !== ""
    x: root.groupLeft + (root.busy ? spinner.width + root.tokens.sp1 : 0)
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.glyph
    color: root.labelColor
    font.family: root.tokens.fontFamily
    font.pixelSize: root.tokens.fontBody
  }

  Text {
    id: labelText
    x: root.groupLeft + root.contentLeading
    width: root.textWidth
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.label
    wrapMode: Text.Wrap
    horizontalAlignment: Text.AlignHCenter
    color: root.labelColor
    font.family: root.tokens.fontFamily
    font.pixelSize: root.tokens.fontBody
    font.weight: root.ghost ? Font.Normal : Font.DemiBold
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    enabled: root.clickable && !root.busy
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
