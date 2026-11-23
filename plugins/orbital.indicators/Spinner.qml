import QtQuick
import qs.Commons

// A turning glyph for "working". Holds still when the shell has animations off.
Text {
  id: root

  required property var tokens
  property int size: tokens.fontBody

  textFormat: Text.PlainText
  text: tokens.glyphSpinner
  font.family: tokens.fontFamily
  font.pixelSize: size
  color: tokens.text
  horizontalAlignment: Text.AlignHCenter
  verticalAlignment: Text.AlignVCenter
  transformOrigin: Item.Center

  RotationAnimator on rotation {
    from: 0
    to: 360
    duration: Math.max(1, Style.duration(root.tokens.spinMs))
    loops: Animation.Infinite
    running: root.visible && Style.duration(root.tokens.spinMs) > 0
  }
}
