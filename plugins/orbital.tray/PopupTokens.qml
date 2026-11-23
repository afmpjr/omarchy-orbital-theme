import QtQuick
import qs.Commons
import qs.Commons as Commons
import "TrayModel.js" as Model

// Every size and colour of the tray card, derived from the theme, so no
// component carries a loose pixel value or a hex. The tray card speaks the same
// visual language as the orbital.indicators card (header, section labels, radius,
// spacing, focus ring, hover), so this is a small copy of that plugin's tokens:
// each Orbital popup plugin keeps working without the other and without orbital.ui.
//
// Spacing: sp1..sp4 go through Style.space. Text: each size is the theme's own
// token, never below its floor. Colours: the theme's text/accent/urgent, with the
// secondary text and the badge colour derived so they stay AA on every surface
// the card has (Model.derivePalette), keeping the hue of the risk colour.
QtObject {
  id: tokens

  // --- inputs ---------------------------------------------------------------
  property string fontFamily: Style.font.family
  property color cardColor: Commons.Color.popups.background
  property color textColor: Commons.Color.popups.text
  property color accentColor: Commons.Color.accent
  property color urgentColor: Commons.Color.urgent

  // --- spacing ----------------------------------------------------------------
  readonly property int sp1: Style.space(4)    // inside a group
  readonly property int sp2: Style.space(8)    // between siblings, card padding
  readonly property int sp3: Style.space(12)   // between icon and text
  readonly property int sp4: Style.space(16)   // reserved

  // --- type (floors: title 14, name 13, body 12, label 11) -------------------------
  readonly property int floorTitle: 14
  readonly property int floorName: 13
  readonly property int floorBody: 12
  readonly property int floorLabel: 11
  readonly property int fontTitle: Model.textPixels(Style.font.title, floorTitle)
  readonly property int fontName: Model.textPixels(Style.font.subtitle, floorName)
  readonly property int fontBody: Model.textPixels(Style.font.body, floorBody)
  readonly property int fontLabel: Model.textPixels(Style.font.bodySmall, floorLabel)
  readonly property real labelLetterSpacing: fontLabel * 0.06
  readonly property real lineHeightFactor: Model.LINE_HEIGHT_FACTOR

  // --- geometry ---------------------------------------------------------------------
  readonly property int cardWidth: Style.space(300)
  readonly property int cell: Style.space(40)
  readonly property int cellGap: sp1
  readonly property int iconFloor: Style.space(24)
  readonly property int iconSize: Model.iconSize(cell, 0.6, iconFloor)
  readonly property int badgeSize: Math.max(16, sp3 + 4)
  readonly property int pillHeight: Math.max(Style.space(24), Math.ceil(fontBody * 1.6))
  readonly property int buttonHeight: Math.max(24, Style.space(28))
  readonly property int headerHeight: Math.max(Style.space(32), Math.ceil(fontTitle * lineHeightFactor))
  readonly property int sectionHeight: Math.max(Style.space(24), Math.ceil(fontLabel * 1.6))
  readonly property int captionHeight: sp2 + Math.ceil(fontName * lineHeightFactor) + Math.ceil(fontBody * lineHeightFactor) + sp1 + outlineWidth
  readonly property int cellRadius: Math.max(Style.space(6), Style.cornerRadius - Style.space(2))
  readonly property int controlRadius: Style.space(8)
  readonly property int ringWidth: Math.max(2, Math.round(sp2 / 4))
  readonly property int outlineWidth: 1
  readonly property int highlightHeight: 1

  // How an idle icon looks: dimmed and desaturated (it is also under an "Idle" label).
  readonly property real idleOpacity: 0.55
  readonly property real idleSaturation: -0.5

  // --- motion (all through Style.duration, so 0 with animations off) ---------------
  readonly property int hoverMs: 90

  // --- glyphs (Nerd Font) -----------------------------------------------------------
  readonly property string glyphManage: ""

  // --- colours ------------------------------------------------------------------------
  function rgba(color) { return { r: color.r, g: color.g, b: color.b, a: color.a } }
  function toColor(value) { return Qt.rgba(value.r, value.g, value.b, value.a === undefined ? 1 : value.a) }
  function tint(color, alpha) { return Qt.rgba(color.r, color.g, color.b, alpha) }

  readonly property var palette: Model.derivePalette(rgba(cardColor), rgba(textColor), rgba(accentColor), rgba(urgentColor))

  // Primary text: the theme's own; black or white only if it cannot be read at all.
  readonly property color text: toColor(Model.readableColor(rgba(textColor), rgba(cardColor), 4.5))
  readonly property color textSecondary: tint(text, palette.secondaryAlpha)
  readonly property color accent: toColor(palette.accent)
  readonly property color urgent: toColor(palette.urgentGlyph)
  readonly property color cardSolid: Qt.rgba(cardColor.r, cardColor.g, cardColor.b, 1)

  readonly property color hover: tint(text, Model.HOVER_ALPHA)
  readonly property color pressed: tint(text, Model.PRESSED_ALPHA)
  readonly property color outline: tint(text, Model.OUTLINE_ALPHA)
  readonly property color highlight: tint(text, Model.HIGHLIGHT_ALPHA)
}
