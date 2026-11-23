import QtQuick

// Small caps section title with its live count ("ON NOW · 3").
Item {
  id: root

  required property var tokens
  property string title: ""
  property int count: 0

  implicitHeight: tokens.sectionHeight
  implicitWidth: label.implicitWidth

  Accessible.role: Accessible.StaticText
  Accessible.name: root.title + ", " + root.count

  Text {
    id: label
    anchors.left: parent.left
    anchors.leftMargin: root.tokens.sp2
    anchors.bottom: parent.bottom
    anchors.bottomMargin: root.tokens.sp1
    textFormat: Text.PlainText
    text: root.title + " · " + root.count
    color: root.tokens.textSecondary
    font.family: root.tokens.fontFamily
    font.pixelSize: root.tokens.fontLabel
    font.bold: true
    font.capitalization: Font.AllUppercase
    font.letterSpacing: root.tokens.labelLetterSpacing
  }
}
