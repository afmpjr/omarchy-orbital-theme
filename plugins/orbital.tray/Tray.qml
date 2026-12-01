import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import Quickshell.Services.SystemTray
import Quickshell.Services.UPower
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "TrayModel.js" as TrayModel

BarWidget {
  id: root
  moduleName: "orbital.tray"

  // The drawer is a card that pops out of the bar (opened by clicking the
  // chevron), not a strip that slides over the neighbouring widgets.
  property bool drawerOpen: false
  property bool managePopupOpen: false
  property bool trayMenuOpen: false
  property var activeTrayItem: null

  IpcHandler {
    id: trayIpc
    target: "omarchy.tray"

    function open(): void { if (!root.drawerOpen) root.toggleDrawer() }
    function close(): void { root.closeDrawer() }
    function toggle(): void { root.toggleDrawer() }
    function toggleDrawer(): void { root.toggleDrawer() }
    function quickAccess(): string {
      return JSON.stringify({
        locale: root.locale,
        powerBatteryPresent: root.powerBatteryPresent,
        powerOnBattery: root.powerOnBattery,
        doctorStatus: root.doctorStatus,
        doctorHealthy: root.doctorHealthy,
        items: root.quickAccessItems.map(function(item) {
          return {
            id: item.id,
            label: item.label,
            ipcTarget: item.ipcTarget,
            ipcMethod: item.ipcMethod,
            hosted: !!root.hostedWidgets[item.id]
          }
        })
      })
    }
    function triggerQuickAccess(id: string): string {
      for (var i = 0; i < root.quickAccessItems.length; i++) {
        if (root.quickAccessItems[i].id === id) {
          root.activateQuickAccessItem(root.quickAccessItems[i])
          return "ok"
        }
      }
      return "unknown"
    }
  }
  property var activeTrayAnchor: null
  readonly property var ipcHandler: trayIpc
  // The chevron button inside the bar; the drawer card anchors to it. Each
  // orientation's layout exposes its own (see horizontalTray / verticalTray).
  readonly property Item chevronItem: trayContent.item ? trayContent.item.chevron : null
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property var pinnedIds: TrayModel.asArray(settings ? settings.pinned : null)
  readonly property var hiddenIds: TrayModel.asArray(settings ? settings.hidden : null)
  readonly property var pinnedItems: bucket("pinned")
  readonly property var allItems: bucket("all")
  // The drawer lists the active icons first (those that need attention carry a
  // badge), then the idle ones under their own label. The keyboard walks them in
  // that visual order.
  readonly property var drawerGroups: TrayModel.groupItems(bucket("drawer"))
  readonly property var activeItems: drawerGroups.active
  readonly property var idleItems: drawerGroups.idle
  readonly property var drawerItems: activeItems.concat(idleItems)
  readonly property int drawerCount: drawerItems.length

  // Live power and system-health state driving conditional Quick Access items.
  // Optional overrides allow deterministic testing in the QML harness.
  property var powerStateOverride: null
  property var doctorStateOverride: null
  property var doctorState: ({})
  property bool doctorStateValid: false
  property double doctorLastModifiedMs: 0
  property bool doctorInitialRead: false
  property double nowTick: Date.now()
  property var hostedWidgets: ({})
  signal quickAccessTriggered(string itemId, string ipcTarget, string ipcMethod)

  readonly property string doctorStatePath: {
    var xdg = Quickshell.env("XDG_STATE_HOME")
    if (xdg && xdg.length > 0) return xdg + "/omarchy-doctor/state.json"
    var home = Quickshell.env("HOME")
    return (home && home.length > 0 ? home : "/home") + "/.local/state/omarchy-doctor/state.json"
  }

  FileView {
    id: doctorStateFile
    path: root.doctorStatePath
    printErrors: false
    watchChanges: true
    onLoaded: {
      try {
        var parsed = JSON.parse(text())
        root.doctorStateValid = !!(parsed && typeof parsed === "object" && !TrayModel.isArrayLike(parsed))
        root.doctorState = root.doctorStateValid ? parsed : ({})
      } catch (e) {
        root.doctorStateValid = false
        root.doctorState = ({})
      }
      root.doctorLastModifiedMs = Date.now()
      root.doctorInitialRead = true
    }
    onLoadFailed: {
      root.doctorStateValid = false
      root.doctorState = ({})
      root.doctorInitialRead = true
    }
  }

  Timer {
    interval: 5000
    running: root.doctorStateOverride === null
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      root.nowTick = Date.now()
      doctorStateFile.reload()
    }
  }

  readonly property string locale: TrayModel.detectLocale()
  readonly property bool powerBatteryPresent: powerStateOverride
    ? powerStateOverride.batteryPresent === true
    : !!(UPower.displayDevice && UPower.displayDevice.isPresent)
  readonly property bool powerOnBattery: powerStateOverride
    ? TrayModel.isOnBatteryPower(powerStateOverride)
    : TrayModel.isOnBatteryPower({
        batteryPresent: powerBatteryPresent,
        onBattery: UPower.onBattery === true
      })
  readonly property string doctorStatus: {
    if (doctorStateOverride && doctorStateOverride.status) return String(doctorStateOverride.status)
    if (doctorStateOverride) {
      return TrayModel.resolveDoctorStatus(
        doctorStateOverride.state,
        doctorStateOverride.valid !== false,
        doctorStateOverride.lastModifiedMs || nowTick,
        nowTick)
    }
    if (!doctorInitialRead) return "ok"
    return TrayModel.resolveDoctorStatus(doctorState, doctorStateValid, doctorLastModifiedMs, nowTick)
  }
  readonly property bool doctorHealthy: TrayModel.isDoctorHealthy(doctorStatus)

  readonly property var quickAccessConfig: settings && settings.quickAccess !== undefined ? settings.quickAccess : null
  readonly property var quickAccessItems: TrayModel.resolveQuickAccessItems(
    quickAccessConfig,
    { batteryPresent: powerBatteryPresent, onBattery: powerOnBattery, doctorHealthy: doctorHealthy },
    locale)
  readonly property int quickAccessCount: quickAccessItems.length
  readonly property var hostedQuickAccessSpecs: TrayModel.hostedQuickAccessSpecs(quickAccessConfig)
  readonly property bool hasDrawer: drawerCount > 0 || quickAccessCount > 0
  readonly property var drawerSectionCounts: [quickAccessCount, activeItems.length, idleItems.length]
  readonly property var drawerFocusOrder: {
    var order = []
    for (var q = 0; q < quickAccessItems.length; q++) order.push(quickAccessItems[q].focusId)
    for (var i = 0; i < drawerItems.length; i++) order.push(String(drawerItems[i].id || ""))
    return order
  }

  readonly property int trayItemExtent: Style.bar.iconSlot
  readonly property int trayItemGap: 0
  // Tray icons in the bar itself: the slot's icon canvas, never smaller than
  // the floor (they used to render at 12px, unreadable next to the neighbouring
  // indicators).
  readonly property int iconFloor: Style.space(16)
  readonly property int barIconSize: TrayModel.iconSize(trayItemExtent, 0.6, iconFloor)

  // Drawer card geometry. Columns come from the widget's shell.json entry
  // (`drawerColumns`, default 5 like the Windows 11 hidden-icons flyout). Every
  // size comes from the tokens (theme-scaled, with floors).
  readonly property int drawerColumns: TrayModel.sanitizeColumns(setting("drawerColumns", 5), 5, 1, 8)
  readonly property int drawerMaxRows: TrayModel.sanitizeColumns(setting("drawerMaxRows", 4), 4, 1, 12)
  readonly property var drawerGrid: TrayModel.sectionedLayout(drawerSectionCounts, {
    columns: drawerColumns,
    cell: cardTokens.cell,
    gap: cardTokens.cellGap
  })
  readonly property int drawerCardWidth: Math.max(cardTokens.cardWidth, drawerGrid.width + 2 * cardTokens.sp2 + drawerScrollGutter)
  readonly property int drawerScrollGutter: drawerScrolls ? cardTokens.sp2 : 0
  // Only the list scrolls, never the header or the legend. The cap is the setting's
  // rows of icons plus the section labels.
  readonly property real drawerListContentHeight: drawerListColumn.implicitHeight
  readonly property int drawerListMax: drawerMaxRows * (cardTokens.cell + cardTokens.cellGap) + 3 * (cardTokens.sectionHeight + cardTokens.sp1 + cardTokens.sp2)
  readonly property int drawerListHeight: Math.ceil(Math.min(drawerListContentHeight, drawerListMax))
  readonly property bool drawerScrolls: drawerListContentHeight > drawerListMax

  // Hover or keyboard focus drives the legend, by icon id (an icon can change
  // group while the card is open); empty means neither. The focus ring only
  // paints once the keyboard has been used, so a mouse user never sees one.
  property string drawerHoverId: ""
  property string drawerFocusId: ""
  property bool drawerKeyboardActive: false
  readonly property int drawerFocusIndex: drawerFocusOrder.indexOf(drawerFocusId)
  readonly property string drawerLegendId: drawerHoverId !== "" ? drawerHoverId : (drawerKeyboardActive ? drawerFocusId : "")
  readonly property var drawerLegendQuickAccessItem: {
    if (!TrayModel.isQuickAccessFocusId(drawerLegendId)) return null
    for (var q = 0; q < quickAccessItems.length; q++) {
      if (quickAccessItems[q].focusId === drawerLegendId) return quickAccessItems[q]
    }
    return null
  }
  readonly property var drawerLegendItem: {
    if (TrayModel.isQuickAccessFocusId(drawerLegendId)) return null
    var at = TrayModel.indexOfItem(drawerItems, drawerLegendId)
    return at >= 0 ? drawerItems[at] : null
  }
  readonly property var drawerLegend: drawerLegendQuickAccessItem
    ? TrayModel.quickAccessCaption(drawerLegendQuickAccessItem, drawerCount, quickAccessCount, locale)
    : (drawerLegendItem
      ? TrayModel.caption(drawerLegendItem, drawerCount)
      : TrayModel.quickAccessCaption(null, drawerCount, quickAccessCount, locale))
  // The cell items on screen, by icon id, to scroll the focused one into view.
  property var cellItems: ({})

  // Read-only handles for the test harness: the card's window size.
  readonly property real drawerImplicitWidth: drawerPopup.implicitWidth
  readonly property real drawerImplicitHeight: drawerPopup.implicitHeight
  readonly property real drawerFlickOffset: drawerFlick.contentY

  PopupTokens {
    id: cardTokens
    fontFamily: root.fontFamily
  }

  // Submenu drill-down state. QsMenuEntry.display() renders a *platform* menu,
  // which Quickshell refuses unless the shell root sets `//@ pragma
  // UseQApplication` - omarchy's shell.qml does not, so every submenu click was
  // a silent no-op ("Cannot display PlatformMenuEntry as quickshell was not
  // started in QApplication mode" in the shell log) and apps whose whole UI is
  // submenus, e.g. radiotray-ng's station list, were unusable. QsMenuEntry
  // inherits QsMenuHandle, so a child entry can feed a nested QsMenuOpener and
  // render inside this popup instead of going through the platform. Each level
  // keeps its own live opener: a child entry is owned by its parent opener's
  // model, so collapsing the stack to a single opener would destroy the very
  // entry being displayed (submenu turns up empty).
  property var submenuStack: []
  readonly property int submenuDepth: submenuStack.length
  readonly property string currentTitle: submenuDepth > 0 ? submenuStack[submenuDepth - 1].title : ""
  readonly property var currentChildren: submenuDepth > 0
    ? submenuStack[submenuDepth - 1].opener.children
    : trayMenuOpener.children

  // Changing level rebuilds the row delegates synchronously, so the next
  // row lands under a cursor that hasn't moved. Submenu clicks used to be
  // silent no-ops, which trained users to click them twice, and that second
  // click would now fire whatever entry took the spot. Ignore row clicks for
  // a beat after each level change; a deliberate follow-up click is slower.
  property bool menuLevelSettling: false

  Component {
    id: submenuOpenerComponent
    QsMenuOpener {}
  }

  Timer {
    id: menuLevelSettleTimer
    interval: 250
    onTriggered: root.menuLevelSettling = false
  }

  function settleMenuLevel() {
    menuLevelSettling = true
    menuLevelSettleTimer.restart()
  }

  function resetTrayMenu() {
    menuLevelSettling = false
    menuLevelSettleTimer.stop()
    // Flickable keeps its offset across a model swap whenever the new content
    // is still tall enough to hold it, so a menu dismissed while scrolled
    // would otherwise reopen part-way down with its first entries off screen.
    trayMenuFlick.contentY = 0
    // Clear the reactive stack before tearing anything down, so no binding can
    // read a partially-destroyed opener while this runs. Then destroy deepest
    // first: an inner opener's menu entry is owned by its parent's children
    // model, so destroying a parent first would invalidate an entry a still-
    // live child opener references.
    var openers = submenuStack
    submenuStack = []
    for (var i = openers.length - 1; i >= 0; i--) openers[i].opener.destroy()
  }

  function enterSubmenu(entry, title) {
    var opener = submenuOpenerComponent.createObject(root, { menu: entry })
    if (!opener) return
    var stack = submenuStack.slice()
    stack.push({ opener: opener, title: title })
    submenuStack = stack
    settleMenuLevel()
  }

  function leaveSubmenu() {
    if (submenuStack.length === 0) return
    var stack = submenuStack.slice()
    var top = stack.pop()
    submenuStack = stack
    top.opener.destroy()
    settleMenuLevel()
  }

  function close() {
    closeDrawer()
    managePopupOpen = false
    trayMenuOpen = false
  }

  function closeDrawer() {
    drawerOpen = false
    drawerHoverId = ""
    drawerFocusId = ""
    drawerKeyboardActive = false
  }

  // Keyboard handling for the drawer card. Returns true when the key was ours.
  function handleDrawerKey(event) {
    var count = drawerFocusOrder.length
    var key = ""
    switch (event.key) {
    case Qt.Key_Escape: closeDrawer(); return true
    case Qt.Key_Left: key = "left"; break
    case Qt.Key_Right: key = "right"; break
    case Qt.Key_Up: key = "up"; break
    case Qt.Key_Down: key = "down"; break
    case Qt.Key_Home: key = "home"; break
    case Qt.Key_End: key = "end"; break
    case Qt.Key_Tab:
    case Qt.Key_Backtab: {
      var backwards = event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)
      focusDrawerIndex(TrayModel.tabFocus(drawerFocusIndex, count, backwards))
      return true
    }
    case Qt.Key_Return:
    case Qt.Key_Enter:
    case Qt.Key_Space: {
      if (drawerFocusIndex >= 0 && drawerFocusIndex < quickAccessCount) {
        activateQuickAccessItem(quickAccessItems[drawerFocusIndex])
      } else if (drawerFocusIndex >= quickAccessCount) {
        activateDrawerItem(drawerItems[drawerFocusIndex - quickAccessCount])
      }
      return true
    }
    // Menu, or Shift+F10: the application's own menu (the same as a right click).
    case Qt.Key_Menu: {
      if (drawerFocusIndex >= quickAccessCount) openDrawerItemMenu(drawerItems[drawerFocusIndex - quickAccessCount])
      return true
    }
    case Qt.Key_F10: {
      if (!(event.modifiers & Qt.ShiftModifier)) return false
      if (drawerFocusIndex >= quickAccessCount) openDrawerItemMenu(drawerItems[drawerFocusIndex - quickAccessCount])
      return true
    }
    // Manage has a visible button; the key is for the keyboard.
    case Qt.Key_M: toggleManage(); return true
    default: return false
    }
    focusDrawerIndex(TrayModel.moveFocusSections(drawerFocusIndex, key, drawerSectionCounts, drawerGrid.columns))
    return true
  }

  function focusDrawerIndex(index) {
    drawerKeyboardActive = true
    drawerHoverId = ""
    var target = index >= 0 && index < drawerFocusOrder.length ? drawerFocusOrder[index] : ""
    drawerFocusId = String(target || "")
    if (drawerFocusId !== "") scrollToCell(drawerFocusId)
  }

  function scrollToCell(id) {
    var cell = cellItems[id]
    if (!cell) return
    // The first row of a group brings its label into view too.
    var top = cell.mapToItem(drawerListColumn, 0, 0).y - cell.revealAbove
    drawerFlick.contentY = TrayModel.scrollOffsetForRect(drawerFlick.contentY, drawerFlick.height, top, cell.height + cell.revealAbove)
  }

  // The drawer, the manage card and an item's menu are mutually exclusive:
  // they share this widget as their popout owner, so the bar will not switch
  // between them for us.
  function toggleDrawer() {
    if (drawerOpen) {
      closeDrawer()
      return
    }
    managePopupOpen = false
    trayMenuOpen = false
    drawerHoverId = ""
    drawerFocusId = ""
    drawerKeyboardActive = false
    drawerOpen = true
  }

  function toggleManage() {
    closeDrawer()
    managePopupOpen = !managePopupOpen
  }

  // Items in the drawer live in the card's own window, which goes away with
  // the card, so their menus anchor to the chevron in the bar instead.
  function openDrawerItemMenu(item) {
    var anchor = root.chevronItem || root
    closeDrawer()
    openTrayMenu(item, anchor, { x: anchor.width / 2, y: anchor.height / 2 })
  }

  function registerHostedWidget(id, item) {
    var next = ({})
    for (var k in hostedWidgets) next[k] = hostedWidgets[k]
    next[id] = item
    hostedWidgets = next
  }

  function unregisterHostedWidget(id) {
    if (!hostedWidgets[id]) return
    var next = ({})
    for (var k in hostedWidgets) if (k !== id) next[k] = hostedWidgets[k]
    hostedWidgets = next
  }

  function fallbackWidgetUrl(widgetId) {
    if (!root.bar || (!root.bar.barWidgetRegistry && !root.bar.shell)) return ""
    var omarchyPath = (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy").replace(/\/$/, "")
    var home = (Quickshell.env("HOME") || "").replace(/\/$/, "")
    if (widgetId === "omarchy.bluetooth") return Qt.resolvedUrl("file://" + omarchyPath + "/shell/plugins/panels/bluetooth/Panel.qml")
    if (widgetId === "omarchy.elsewhen") return Qt.resolvedUrl("file://" + omarchyPath + "/shell/plugins/panels/elsewhen/Panel.qml")
    if (widgetId === "omaplug" && home !== "") return Qt.resolvedUrl("file://" + home + "/.config/omarchy/plugins/omaplug/BarWidget.qml")
    return ""
  }

  function quickAccessWidgetSettings(widgetId) {
    var map = settings && settings.quickAccessSettings && typeof settings.quickAccessSettings === "object"
      ? settings.quickAccessSettings : null
    return map && map[widgetId] && typeof map[widgetId] === "object"
      ? TrayModel.clonePlainValue(map[widgetId]) : ({})
  }

  function activateQuickAccessItem(qaItem) {
    if (!qaItem) return
    closeDrawer()
    quickAccessTriggered(String(qaItem.id || ""), String(qaItem.ipcTarget || ""), String(qaItem.ipcMethod || "toggle"))
    var hosted = hostedWidgets[qaItem.id]
    if (hosted) {
      if (typeof hosted.open === "function") { hosted.open(); return }
      if (typeof hosted.toggle === "function") { hosted.toggle(); return }
      if (typeof hosted.togglePanel === "function") { hosted.togglePanel(); return }
    }
    var cmd = TrayModel.toArray(qaItem.command)
    if (cmd && cmd.length > 0) {
      Quickshell.execDetached(cmd)
      return
    }
    if (qaItem.ipcTarget) {
      Quickshell.execDetached(["omarchy-shell", qaItem.ipcTarget, qaItem.ipcMethod || "toggle"])
    }
  }

  function activateDrawerItem(item) {
    if (item.onlyMenu) {
      openDrawerItemMenu(item)
      return
    }
    closeDrawer()
    item.activate()
  }

  function openTrayMenu(item, anchorItem, mouse) {
    if (!item || !item.menu) {
      var point = anchorItem.QsWindow.contentItem.mapFromItem(anchorItem, mouse.x, mouse.y)
      item.display(anchorItem.QsWindow.window, point.x, point.y)
      return
    }

    // Reset before switching items: trayMenuOpener.menu binds to
    // activeTrayItem.menu, so assigning a new item invalidates the old root's
    // children immediately, before any nested opener referencing them would
    // otherwise get torn down.
    resetTrayMenu()
    activeTrayItem = item
    activeTrayAnchor = anchorItem
    trayMenuOpen = true
  }

  function trayIconSource(icon) {
    // Quickshell already resolves the tray icon into a ready-to-use image://
    // URL, including a "?path=" fallback search dir for apps that ship their
    // tray icon outside a standard theme (e.g. Steam's flat public/ dir). Hand
    // it straight to IconImage; guessing a theme sub-directory here only broke
    // apps whose layout didn't match the guess.
    //
    // The icon string itself comes from a tray application over
    // StatusNotifierItem/DBusMenu, though -- not from Quickshell -- so a
    // malicious or buggy one could set it to any scheme (http(s)://,
    // file://, a bare local path) instead of the image:// URL this shell
    // expects, turning an icon property into an unwanted network request or
    // arbitrary local file read the moment it's handed to Image.source.
    // Only ever pass through the one scheme this shell's own icon
    // resolution actually produces; anything else loads nothing.
    return safeTraySource(icon)
  }

  // Shared allowlist for anything handed to an Image.source that ultimately
  // came from a tray application (icon or menu-item icon): only Quickshell's
  // own resolved image:// URLs pass, everything else is dropped rather than
  // handed to Image, which would otherwise fetch/read whatever scheme and
  // destination the string names.
  function safeTraySource(icon) {
    var value = String(icon || "")
    return value.indexOf("image://") === 0 ? value : ""
  }

  // Symbolic icons ship a fixed fill (often near-white) that the host is meant
  // to recolor to its foreground; detect them by the freedesktop "-symbolic"
  // name suffix so they can be tinted instead of rendered as-is.
  function iconIsSymbolic(icon) {
    var name = String(icon || "").split("?")[0]
    return name.slice(-9) === "-symbolic"
  }

  function trayTooltip(item) {
    return TrayModel.displayName(item)
  }

  function classifyItem(item) {
    return TrayModel.classify(item.id, pinnedIds, hiddenIds)
  }

  function ownedByOmarchy(item) {
    var layout = root.bar && root.bar.layoutConfig ? root.bar.layoutConfig : null
    return TrayModel.ownedByOmarchy(item, layout)
  }

  function bucket(category) {
    var values = SystemTray.items.values
    var result = []
    for (var i = 0; i < values.length; i++) {
      var item = values[i]
      // Idle icons live in the drawer (under "Idle"); nowhere else shows them.
      if (item.status === Status.Passive && category !== "drawer") continue
      if (ownedByOmarchy(item)) continue
      if (category === "all") {
        result.push(item)
        continue
      }
      if (classifyItem(item) === category) result.push(item)
    }
    if (category === "pinned") return TrayModel.sortPinnedItems(result, pinnedIds)
    return result
  }

  function persistTrayState(pinned, hidden) {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.updateEntryInline !== "function") return
    var id = root.moduleName || "orbital.tray"
    root.bar.shell.updateEntryInline(id, { id: id, pinned: pinned, hidden: hidden })
  }

  function togglePin(iid) {
    var p = pinnedIds.slice(), h = hiddenIds.slice()
    var idx = p.indexOf(iid)
    if (idx !== -1) p.splice(idx, 1)
    else {
      p.push(iid)
      var hi = h.indexOf(iid)
      if (hi !== -1) h.splice(hi, 1)
    }
    persistTrayState(p, h)
  }

  function toggleHide(iid) {
    var p = pinnedIds.slice(), h = hiddenIds.slice()
    var idx = h.indexOf(iid)
    if (idx !== -1) h.splice(idx, 1)
    else {
      h.push(iid)
      var pi = p.indexOf(iid)
      if (pi !== -1) p.splice(pi, 1)
    }
    persistTrayState(p, h)
  }

  visible: pinnedItems.length > 0 || root.hasDrawer
  clip: false
  implicitWidth: root.vertical ? root.barSize : trayContent.implicitWidth
  implicitHeight: root.vertical ? trayContent.implicitHeight : root.barSize

  // Invisible host for bar-widget-only panels moved off the bar (Bluetooth,
  // Plugin Manager, Elsewhen) so their popups anchor to the Tray chevron and
  // their native IPC targets stay alive.
  Item {
    id: quickAccessHost
    x: root.chevronItem ? root.chevronItem.x + root.chevronItem.width / 2 : root.width / 2
    y: root.chevronItem ? root.chevronItem.y : 0
    width: 0
    height: 0
    visible: false

    Repeater {
      model: root.hostedQuickAccessSpecs
      delegate: Loader {
        id: qaWidgetLoader
        required property var modelData
        readonly property string widgetId: String(modelData.id || "")
        readonly property var registryWidgets: root.bar && root.bar.barWidgetRegistry ? root.bar.barWidgetRegistry.widgets : null
        readonly property var registryEntry: registryWidgets && registryWidgets[widgetId] ? registryWidgets[widgetId] : null
        readonly property url fallbackUrl: root.fallbackWidgetUrl(widgetId)
        readonly property var resolvedComponent: registryEntry && registryEntry.component ? registryEntry.component : null
        readonly property url resolvedUrl: resolvedComponent ? "" : fallbackUrl

        active: !(root.settings && root.settings.hostQuickAccess === false) && (!!resolvedComponent || String(resolvedUrl) !== "")
        sourceComponent: resolvedComponent
        source: resolvedUrl

        onLoaded: {
          if (!item) return
          if ("bar" in item) item.bar = root.bar
          if ("moduleName" in item) item.moduleName = widgetId
          if ("settings" in item) item.settings = root.quickAccessWidgetSettings(widgetId)
          root.registerHostedWidget(widgetId, item)
        }
        Component.onDestruction: root.unregisterHostedWidget(widgetId)
      }
    }
  }

  Loader {
    id: trayContent
    anchors.fill: parent
    sourceComponent: root.vertical ? verticalTray : horizontalTray
  }

  Component {
    id: horizontalTray

    // Chevron (only when something lives in the drawer) followed by the
    // pinned icons. Nothing here moves or reaches outside the widget's own
    // box: the drawer's icons are in the popup card.
    Item {
      id: horizontalTrayRoot

      readonly property Item chevron: expandIcon
      readonly property int chevronWidth: root.hasDrawer ? expandIcon.implicitWidth : 0

      implicitWidth: chevronWidth + pinnedRow.implicitWidth
      implicitHeight: root.barSize

      BarIconButton {
        id: expandIcon
        bar: root.bar
        visible: root.hasDrawer
        x: 0
        text: TrayModel.chevronGlyph(root.bar ? root.bar.position : "bottom", root.drawerOpen)
        tooltipText: root.drawerOpen ? "Close tray" : "Show hidden icons"
        onPressed: function(button) {
          if (button === Qt.RightButton) root.toggleManage()
          else if (button === Qt.LeftButton) root.toggleDrawer()
        }
      }

      Row {
        id: pinnedRow
        x: horizontalTrayRoot.chevronWidth
        anchors.verticalCenter: parent.verticalCenter
        spacing: root.trayItemGap
        Repeater {
          model: root.pinnedItems
          TrayItem {}
        }
      }
    }
  }

  Component {
    id: verticalTray

    Item {
      id: verticalTrayRoot

      readonly property Item chevron: expandIcon
      readonly property int chevronHeight: root.hasDrawer ? expandIcon.implicitHeight : 0

      implicitWidth: root.barSize
      implicitHeight: chevronHeight + pinnedCol.implicitHeight

      BarIconButton {
        id: expandIcon
        bar: root.bar
        visible: root.hasDrawer
        y: 0
        text: TrayModel.chevronGlyph(root.bar ? root.bar.position : "left", root.drawerOpen)
        tooltipText: root.drawerOpen ? "Close tray" : "Show hidden icons"
        onPressed: function(button) {
          if (button === Qt.RightButton) root.toggleManage()
          else if (button === Qt.LeftButton) root.toggleDrawer()
        }
      }

      Column {
        id: pinnedCol
        y: verticalTrayRoot.chevronHeight
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: root.trayItemGap
        Repeater {
          model: root.pinnedItems
          TrayItem {}
        }
      }
    }
  }

  // The drawer: a card that rises out of the bar above (or beside, on a
  // vertical bar) the chevron. PopupCard does the anchoring, clamps the card
  // inside the screen and dismisses it on an outside click. Same language as the
  // indicators card: header with a count and a visible Manage button, section
  // labels, a fixed legend; elevation is the theme's border plus a one-pixel
  // highlight (no drop shadow: the card is the window).
  PopupCard {
    id: drawerPopup
    anchorItem: root.chevronItem || root
    owner: root
    bar: root.bar
    open: root.drawerOpen && root.hasDrawer
    // As far from the bar as the bar floats from the screen edge.
    margin: TrayModel.popupGap(root.bar ? root.bar.floatGap : 0, Style.gapsOut)
    padding: cardTokens.sp2

    contentWidth: drawerPopup.fittedContentWidth(root.drawerCardWidth)
    contentHeight: drawerPopup.fittedContentHeight(cardTokens.headerHeight + cardTokens.sp2 + root.drawerListHeight + cardTokens.sp2 + cardTokens.captionHeight)

    // A Connections child would be assigned to PopupCard's default (visual
    // children) property and fail to load, so listen with a plain handler.
    onOpenChanged: {
      if (drawerPopup.open) Qt.callLater(function() { drawerKeys.forceActiveFocus() })
    }

    Item {
      id: drawerKeys
      anchors.fill: parent
      focus: true
      Keys.onPressed: function(event) {
        if (root.handleDrawerKey(event)) event.accepted = true
      }

      Rectangle {
        x: Style.cornerRadius - drawerPopup.padding
        y: -drawerPopup.padding
        width: parent.width + 2 * (drawerPopup.padding - Style.cornerRadius)
        height: cardTokens.highlightHeight
        color: cardTokens.highlight
      }

      Column {
        anchors.fill: parent
        spacing: cardTokens.sp2

        Item {
          width: parent.width
          height: cardTokens.headerHeight

          Text {
            anchors.left: parent.left
            anchors.leftMargin: cardTokens.sp2
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Tray"
            color: cardTokens.text
            font.family: cardTokens.fontFamily
            font.pixelSize: cardTokens.fontTitle
            font.bold: true
          }

          Row {
            anchors.right: parent.right
            anchors.rightMargin: cardTokens.sp2
            anchors.verticalCenter: parent.verticalCenter
            spacing: cardTokens.sp2

            CountPill { anchors.verticalCenter: parent.verticalCenter }
            ManageButton { anchors.verticalCenter: parent.verticalCenter }
          }
        }

        Flickable {
          id: drawerFlick
          width: parent.width
          height: root.drawerListHeight
          contentWidth: width
          contentHeight: drawerListColumn.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: root.drawerScrolls

          ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

          Column {
            id: drawerListColumn
            width: drawerFlick.width - root.drawerScrollGutter
            spacing: cardTokens.sp1

            SectionLabel {
              visible: root.quickAccessItems.length > 0
              width: parent.width
              tokens: cardTokens
              title: TrayModel.quickAccessSectionTitle(root.locale)
              count: root.quickAccessItems.length
            }

            Grid {
              visible: root.quickAccessItems.length > 0
              x: cardTokens.sp1
              columns: root.drawerGrid.columns
              spacing: cardTokens.cellGap

              Repeater {
                model: root.quickAccessItems
                QuickAccessCell {}
              }
            }

            SectionLabel {
              visible: root.activeItems.length > 0
              width: parent.width
              tokens: cardTokens
              title: "Active"
              count: root.activeItems.length
            }

            Grid {
              visible: root.activeItems.length > 0
              x: cardTokens.sp1
              columns: root.drawerGrid.columns
              spacing: cardTokens.cellGap

              Repeater {
                model: root.activeItems
                DrawerCell {}
              }
            }

            SectionLabel {
              visible: root.idleItems.length > 0
              width: parent.width
              tokens: cardTokens
              title: "Idle"
              count: root.idleItems.length
            }

            Grid {
              visible: root.idleItems.length > 0
              x: cardTokens.sp1
              columns: root.drawerGrid.columns
              spacing: cardTokens.cellGap

              Repeater {
                model: root.idleItems
                DrawerCell {}
              }
            }
          }
        }

        // The legend names the icon under the pointer or keyboard focus and says
        // what state it is in. Fixed height, so the card does not jump as the
        // pointer moves, and it sits below the grid, so it never covers an icon
        // the way a floating tooltip would. Names come from the application and
        // have no limit: one line, elided here; the full name is the accessible
        // name and is in the Manage panel.
        Item {
          id: legend
          width: parent.width
          height: cardTokens.captionHeight

          Accessible.role: Accessible.StaticText
          Accessible.name: root.drawerLegend.name + ", " + root.drawerLegend.state

          Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: cardTokens.outlineWidth
            color: cardTokens.outline
          }

          Column {
            anchors.left: parent.left
            anchors.leftMargin: cardTokens.sp2
            anchors.right: parent.right
            anchors.rightMargin: cardTokens.sp2
            anchors.bottom: parent.bottom
            anchors.bottomMargin: cardTokens.sp1

            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              maximumLineCount: 1
              text: root.drawerLegend.name
              color: root.drawerLegend.idle ? cardTokens.textSecondary : cardTokens.text
              font.family: cardTokens.fontFamily
              font.pixelSize: cardTokens.fontName
              font.weight: root.drawerLegend.idle ? Font.Medium : Font.Bold
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              elide: Text.ElideRight
              maximumLineCount: 1
              text: root.drawerLegend.state
              color: cardTokens.textSecondary
              font.family: cardTokens.fontFamily
              font.pixelSize: cardTokens.fontBody
            }
          }
        }
      }
    }
  }

  PopupCard {
    id: managePopup
    anchorItem: root
    owner: root
    bar: root.bar
    open: root.managePopupOpen
    contentWidth: managePopup.fittedContentWidth(Style.space(300))
    contentHeight: managePopup.fittedContentHeight(manageColumn.implicitHeight)

    Column {
      id: manageColumn
      anchors.fill: parent
      spacing: Style.space(8)

      Text {
        text: "Tray icons"
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.bold: true
      }

      Text {
        text: "Pinned icons stay visible. Hidden icons never show."
        color: Qt.darker(root.foreground, 1.4)
        font.family: root.fontFamily
        font.pixelSize: Style.font.caption
        wrapMode: Text.WordWrap
        width: parent.width
      }

      Text {
        visible: root.allItems.length === 0
        text: "No tray items reporting."
        color: Qt.darker(root.foreground, 1.5)
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        font.italic: true
      }

      Repeater {
        model: root.allItems
        delegate: Item {
          id: rowRoot
          required property var modelData
          required property int index
          width: manageColumn.width
          implicitHeight: 28

          readonly property string itemId: String(modelData.id || "")
          readonly property string displayName: {
            var t = String(modelData.title || "").trim()
            if (t) return t
            var tt = String(modelData.tooltipTitle || "").trim()
            if (tt) return tt
            var id = String(modelData.id || "")
            var slash = id.lastIndexOf("/")
            return slash !== -1 ? id.substring(slash + 1) : (id || "Unknown")
          }
          readonly property bool isPinned: root.pinnedIds.indexOf(itemId) !== -1
          readonly property bool isHidden: root.hiddenIds.indexOf(itemId) !== -1

          TrayIcon {
            id: rowIcon
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            width: 16
            height: 16
            icon: rowRoot.modelData.icon
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: rowIcon.right
            anchors.leftMargin: Style.space(10)
            anchors.right: rowHideBtn.left
            anchors.rightMargin: Style.space(8)
            text: rowRoot.displayName
            // displayName ultimately comes from a tray application's own
            // title/tooltipTitle/id over StatusNotifierItem, not this
            // shell -- force plain text so it can't smuggle rich-text
            // markup into Qt's default Text.AutoText.
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          Button {
            id: rowPinBtn
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            iconText: "\uf08d"
            text: rowRoot.isPinned ? "Unpin" : "Pin"
            foreground: root.foreground
            horizontalPadding: 8
            verticalPadding: 3
            iconSize: Style.font.bodySmall
            fontSize: Style.font.bodySmall
            onClicked: root.togglePin(rowRoot.itemId)
          }

          Button {
            id: rowHideBtn
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: rowPinBtn.left
            anchors.rightMargin: Style.space(6)
            iconText: "\uf06e"
            text: rowRoot.isHidden ? "Show" : "Hide"
            foreground: root.foreground
            horizontalPadding: 8
            verticalPadding: 3
            iconSize: Style.font.bodySmall
            fontSize: Style.font.bodySmall
            onClicked: root.toggleHide(rowRoot.itemId)
          }
        }
      }
    }
  }

  QsMenuOpener {
    id: trayMenuOpener
    menu: root.activeTrayItem ? root.activeTrayItem.menu : null
  }

  PopupCard {
    id: trayMenuPopup
    anchorItem: root.activeTrayAnchor || root
    owner: root
    bar: root.bar
    open: root.trayMenuOpen
    // The card fades out over 140ms (visible stays true for that whole time --
    // see PopupCard's own visible: open || card.opacity > 0), so resetting on
    // "open" would swap a live submenu for the root menu mid-fade: a visible
    // flash, and a resize/reposition if the two have different geometry. Wait
    // for the fade to actually finish. Switching to a different tray item
    // still resets immediately, from openTrayMenu() itself.
    onVisibleChanged: if (!visible) root.resetTrayMenu()
    padding: Style.space(8)
    borderColor: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.45)
    contentWidth: trayMenuPopup.fittedContentWidth(Style.space(232))
    contentHeight: trayMenuPopup.fittedContentHeight(menuHeaderHeight + trayMenuColumn.implicitHeight, Style.space(420))

    // Column skips invisible children but keeps reporting their height, so
    // read the header's extent through its own visibility.
    readonly property int menuHeaderHeight: menuHeader.visible ? menuHeader.implicitHeight : 0

    Column {
      id: trayMenuLayout
      anchors.fill: parent
      spacing: 0

      // Header for a drilled-into submenu: names where we are and walks back
      // out. Pinned above the Flickable rather than scrolling with the rows,
      // so the way back stays reachable in a submenu taller than the card.
      // Only present below the root level, so the root menu is unchanged.
      Column {
        id: menuHeader
        visible: root.submenuDepth > 0
        width: trayMenuLayout.width
        spacing: 0

        Item {
          id: menuBackRow
          width: menuHeader.width
          implicitHeight: Style.space(30)

          Rectangle {
            anchors.fill: parent
            radius: Math.max(2, Style.cornerRadius)
            color: backMouse.containsMouse ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent"
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            width: Style.space(22)
            horizontalAlignment: Text.AlignHCenter
            text: "\u2039"
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
          }

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: Style.space(28)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            text: root.currentTitle
            // currentTitle comes from a submenu entry's title, set by the
            // tray application over DBusMenu -- not this shell.
            textFormat: Text.PlainText
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
          }

          MouseArea {
            id: backMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (root.menuLevelSettling) return
              // Reset before the model swap so the parent level shows from
              // the top (same ordering as the row delegate below).
              trayMenuFlick.contentY = 0
              root.leaveSubmenu()
            }
          }
        }

        Item {
          width: menuHeader.width
          implicitHeight: Style.space(11)

          Rectangle {
            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.right: parent.right
            anchors.rightMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            height: 1
            color: Commons.Color.popups.border
            opacity: 0.45
          }
        }
      }

      Flickable {
        id: trayMenuFlick
        width: trayMenuLayout.width
        height: trayMenuLayout.height - trayMenuPopup.menuHeaderHeight
        contentWidth: width
        contentHeight: trayMenuColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.VerticalFlick
        interactive: contentHeight > height

        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: trayMenuColumn
          width: trayMenuFlick.width
          spacing: 0

          Repeater {
            model: root.currentChildren

            delegate: Item {
              id: menuRow
              required property var modelData
              required property int index

              readonly property string rowText: String(modelData.text || "")
              readonly property string activeTitle: root.activeTrayItem ? String(root.activeTrayItem.title || root.activeTrayItem.id || "") : ""
              // Both only ever describe the root menu; inside a submenu the first
              // rows are real entries and must not be swallowed.
              readonly property bool atRoot: root.submenuDepth === 0
              readonly property bool rootTitleEntry: atRoot && index === 0 && modelData.hasChildren && rowText.toLowerCase() === activeTitle.toLowerCase()
              readonly property bool leadingSeparator: atRoot && modelData.isSeparator && index <= 1
              readonly property bool hiddenRow: rootTitleEntry || leadingSeparator

              visible: !hiddenRow
              width: trayMenuColumn.width
              implicitHeight: hiddenRow ? 0 : (modelData.isSeparator ? Style.space(11) : Style.space(30))
              opacity: modelData.enabled ? 1.0 : 0.45

              Rectangle {
                visible: menuRow.modelData.isSeparator
                anchors.left: parent.left
                anchors.leftMargin: Style.space(10)
                anchors.right: parent.right
                anchors.rightMargin: Style.space(10)
                anchors.verticalCenter: parent.verticalCenter
                height: 1
                color: Commons.Color.popups.border
                opacity: 0.45
              }

              Rectangle {
                visible: !menuRow.modelData.isSeparator
                anchors.fill: parent
                radius: Math.max(2, Style.cornerRadius)
                color: rowMouse.containsMouse && menuRow.modelData.enabled ? Style.hoverFillFor(root.foreground, root.foreground) : "transparent"
              }

              Text {
                visible: !menuRow.modelData.isSeparator && menuRow.modelData.buttonType !== QsMenuButtonType.None
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                width: Style.space(22)
                horizontalAlignment: Text.AlignHCenter
                text: menuRow.modelData.checkState === Qt.Checked ? "\uf00c" : ""
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              Image {
                id: menuIcon
                visible: !menuRow.modelData.isSeparator && root.safeTraySource(menuRow.modelData.icon) !== ""
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Style.space(24)
                width: Style.space(16)
                height: Style.space(16)
                fillMode: Image.PreserveAspectFit
                // Decode at physical pixels: IconImage uses the logical size,
                // which leaves PNG icons upscaled and blurry on HiDPI displays.
                sourceSize.width: width * Screen.devicePixelRatio
                sourceSize.height: height * Screen.devicePixelRatio
                source: root.safeTraySource(menuRow.modelData.icon)
              }

              Text {
                visible: !menuRow.modelData.isSeparator
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: menuIcon.visible ? Style.space(46) : Style.space(28)
                anchors.right: submenuGlyph.left
                anchors.rightMargin: Style.space(8)
                text: menuRow.rowText
                // rowText is a DBusMenu item's own label text, set by the
                // tray application -- not this shell.
                textFormat: Text.PlainText
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                elide: Text.ElideRight
              }

              Text {
                id: submenuGlyph
                visible: !menuRow.modelData.isSeparator && menuRow.modelData.hasChildren
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: Style.space(10)
                text: "\u203a"
                color: root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
              }

              MouseArea {
                id: rowMouse
                anchors.fill: parent
                hoverEnabled: true
                enabled: !menuRow.modelData.isSeparator && menuRow.modelData.enabled
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: {
                  if (root.menuLevelSettling) return
                  if (menuRow.modelData.hasChildren) {
                    // Reset scroll BEFORE swapping the model: the swap destroys
                    // this delegate synchronously and ids stop resolving after.
                    trayMenuFlick.contentY = 0
                    root.enterSubmenu(menuRow.modelData, menuRow.rowText)
                  } else {
                    menuRow.modelData.triggered()
                    root.close()
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  // Renders a tray icon, recoloring symbolic icons to the bar foreground so
  // they stay visible on any theme (a raw symbolic icon keeps its baked-in
  // fill and disappears against a matching background).
  component TrayIcon: Item {
    id: trayIconRoot
    required property var icon
    // What symbolic icons are recoloured to: the bar foreground in the bar,
    // the popup's own readable text colour inside the drawer card.
    property color tint: root.foreground
    // An idle icon is desaturated (the cell also dims it and labels the group).
    property bool dimmed: false
    readonly property bool symbolic: root.iconIsSymbolic(icon)
    readonly property bool effected: symbolic || dimmed

    Image {
      id: trayIconImage
      anchors.fill: parent
      fillMode: Image.PreserveAspectFit
      // Decode at physical pixels: IconImage uses the logical size,
      // which leaves PNG icons upscaled and blurry on HiDPI displays.
      sourceSize.width: Math.round(Math.min(width, height) * Screen.devicePixelRatio)
      sourceSize.height: Math.round(Math.min(width, height) * Screen.devicePixelRatio)
      source: root.trayIconSource(trayIconRoot.icon)
      // Kept as a hidden layer so the effect can sample it as a texture.
      visible: !trayIconRoot.effected
      layer.enabled: trayIconRoot.effected
    }

    MultiEffect {
      anchors.fill: trayIconImage
      source: trayIconImage
      visible: trayIconRoot.effected
      colorization: trayIconRoot.symbolic ? 1.0 : 0.0
      colorizationColor: trayIconRoot.tint
      saturation: trayIconRoot.dimmed && !trayIconRoot.symbolic ? cardTokens.idleSaturation : 0.0
    }
  }

  // One icon in the drawer grid. Left click activates, right click (or the Menu
  // key) opens the item's menu, hover names it in the legend; the ring appears for
  // keyboard focus only. An idle icon is dimmed; one that needs attention carries
  // a badge (a shape, not only a colour).
  component DrawerCell: Item {
    id: cell

    required property var modelData
    required property int index

    readonly property string itemId: String(modelData.id || "")
    readonly property bool idle: TrayModel.isIdle(modelData)
    readonly property bool attention: TrayModel.needsAttention(modelData)
    readonly property bool hot: cellMouse.containsMouse
    readonly property bool ringed: root.drawerKeyboardActive && root.drawerFocusId === itemId
    // The first row of a group reveals its label when focus scrolls it into view.
    readonly property real revealAbove: Math.floor(index / root.drawerGrid.columns) === 0 ? cardTokens.sectionHeight + cardTokens.sp1 : 0

    width: cardTokens.cell
    height: cardTokens.cell

    Accessible.role: Accessible.Button
    Accessible.name: TrayModel.accessibleName(cell.modelData)
    Accessible.description: TrayModel.statusLabel(cell.modelData)

    Component.onCompleted: root.cellItems[cell.itemId] = cell
    Component.onDestruction: if (root.cellItems[cell.itemId] === cell) delete root.cellItems[cell.itemId]

    Rectangle {
      anchors.fill: parent
      radius: cardTokens.cellRadius
      color: cellMouse.pressed ? cardTokens.pressed : cell.hot || cell.ringed ? cardTokens.hover : "transparent"
      border.width: cell.ringed ? cardTokens.ringWidth : 0
      border.color: cardTokens.accent

      Behavior on color {
        ColorAnimation { duration: Style.duration(cardTokens.hoverMs) }
      }
    }

    TrayIcon {
      anchors.centerIn: parent
      width: cardTokens.iconSize
      height: cardTokens.iconSize
      icon: cell.modelData.icon
      tint: cardTokens.text
      dimmed: cell.idle
      opacity: cell.idle ? cardTokens.idleOpacity : 1.0
    }

    Rectangle {
      visible: cell.attention
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: cardTokens.sp1 / 2
      anchors.rightMargin: cardTokens.sp1 / 2
      width: cardTokens.badgeSize
      height: cardTokens.badgeSize
      radius: width / 2
      color: cardTokens.urgent
      border.width: cardTokens.ringWidth
      border.color: cardTokens.cardSolid

      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "!"
        color: cardTokens.cardSolid
        font.family: cardTokens.fontFamily
        font.pixelSize: cardTokens.fontLabel
        font.bold: true
      }
    }

    MouseArea {
      id: cellMouse
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: {
        root.drawerKeyboardActive = false
        root.drawerHoverId = cell.itemId
      }
      onExited: if (root.drawerHoverId === cell.itemId) root.drawerHoverId = ""
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          root.openDrawerItemMenu(cell.modelData)
        } else if (mouse.button === Qt.MiddleButton) {
          root.closeDrawer()
          cell.modelData.secondaryActivate()
        } else {
          root.activateDrawerItem(cell.modelData)
        }
      }
    }
  }

  component QuickAccessCell: Item {
    id: qaCell

    required property var modelData
    required property int index

    readonly property string focusId: String(modelData.focusId || "")
    readonly property bool hot: qaCellMouse.containsMouse
    readonly property bool ringed: root.drawerKeyboardActive && root.drawerFocusId === focusId
    readonly property real revealAbove: Math.floor(index / root.drawerGrid.columns) === 0 ? cardTokens.sectionHeight + cardTokens.sp1 : 0

    width: cardTokens.cell
    height: cardTokens.cell

    Accessible.role: Accessible.Button
    Accessible.name: String(modelData.accessibleName || modelData.label || "")
    Accessible.description: String(modelData.description || "")

    Component.onCompleted: root.cellItems[qaCell.focusId] = qaCell
    Component.onDestruction: if (root.cellItems[qaCell.focusId] === qaCell) delete root.cellItems[qaCell.focusId]

    Rectangle {
      anchors.fill: parent
      radius: cardTokens.cellRadius
      color: qaCellMouse.pressed ? cardTokens.pressed : qaCell.hot || qaCell.ringed ? cardTokens.hover : "transparent"
      border.width: qaCell.ringed ? cardTokens.ringWidth : 0
      border.color: cardTokens.accent

      Behavior on color {
        ColorAnimation { duration: Style.duration(cardTokens.hoverMs) }
      }
    }

    Text {
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: String(qaCell.modelData.glyph || "")
      color: cardTokens.text
      font.family: cardTokens.fontFamily
      font.pixelSize: cardTokens.fontTitle
    }

    MouseArea {
      id: qaCellMouse
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: {
        root.drawerKeyboardActive = false
        root.drawerHoverId = qaCell.focusId
      }
      onExited: if (root.drawerHoverId === qaCell.focusId) root.drawerHoverId = ""
      onClicked: root.activateQuickAccessItem(qaCell.modelData)
    }
  }

  // "7 icons" in the header: a neutral pill (the count is information, not state).
  component CountPill: Rectangle {
    id: pill

    implicitHeight: cardTokens.pillHeight
    implicitWidth: pillLabel.implicitWidth + 2 * cardTokens.sp2
    height: implicitHeight
    width: implicitWidth
    radius: height / 2
    color: "transparent"
    border.width: cardTokens.outlineWidth
    border.color: cardTokens.outline

    Accessible.role: Accessible.StaticText
    Accessible.name: TrayModel.drawerSummaryText(root.drawerCount, root.quickAccessCount, root.locale)

    Text {
      id: pillLabel
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: TrayModel.drawerSummaryText(root.drawerCount, root.quickAccessCount, root.locale)
      color: cardTokens.textSecondary
      font.family: cardTokens.fontFamily
      font.pixelSize: cardTokens.fontBody
      font.weight: Font.Medium
    }
  }

  // The visible way into the Manage panel (it used to be a right click on the
  // chevron, which stays as a shortcut).
  component ManageButton: Rectangle {
    id: manage

    readonly property bool hot: manageMouse.containsMouse

    implicitHeight: cardTokens.buttonHeight
    implicitWidth: manageRow.implicitWidth + 2 * cardTokens.sp2
    height: implicitHeight
    width: implicitWidth
    radius: cardTokens.controlRadius
    color: manageMouse.pressed ? cardTokens.pressed : manage.hot ? cardTokens.hover : "transparent"
    border.width: cardTokens.outlineWidth
    border.color: cardTokens.outline

    Accessible.role: Accessible.Button
    Accessible.name: "Manage tray icons"
    Accessible.onPressAction: root.toggleManage()

    Behavior on color {
      ColorAnimation { duration: Style.duration(cardTokens.hoverMs) }
    }

    Row {
      id: manageRow
      anchors.centerIn: parent
      spacing: cardTokens.sp1

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: cardTokens.glyphManage
        color: cardTokens.text
        font.family: cardTokens.fontFamily
        font.pixelSize: cardTokens.fontBody
      }

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: "Manage"
        color: cardTokens.text
        font.family: cardTokens.fontFamily
        font.pixelSize: cardTokens.fontBody
        font.weight: Font.DemiBold
      }
    }

    MouseArea {
      id: manageMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: root.toggleManage()
    }
  }

  component TrayItem: Item {
    id: trayItemRoot

    required property var modelData

    visible: modelData.status !== Status.Passive
    implicitWidth: visible ? root.trayItemExtent : 0
    implicitHeight: visible ? root.trayItemExtent : 0

    function displayMenu(mouse) {
      root.openTrayMenu(trayItemRoot.modelData, trayItemRoot, mouse)
    }

    TrayIcon {
      anchors.centerIn: parent
      width: root.barIconSize
      height: root.barIconSize
      icon: trayItemRoot.modelData.icon
    }

    MouseArea {
      id: mouseArea
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onEntered: if (root.bar) root.bar.showTooltip(trayItemRoot, root.trayTooltip(modelData))
      onExited: if (root.bar) root.bar.hideTooltip(trayItemRoot)
      onPressed: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          // Shift + right-click manages the tray. The chevron is the usual
          // way in, but it is absent while every icon is pinned.
          if (mouse.modifiers & Qt.ShiftModifier) root.toggleManage()
          else trayItemRoot.displayMenu(mouse)
          mouse.accepted = true
        }
      }
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) {
          mouse.accepted = true
        } else if (mouse.button === Qt.MiddleButton) {
          trayItemRoot.modelData.secondaryActivate()
        } else if (trayItemRoot.modelData.onlyMenu) {
          trayItemRoot.displayMenu(mouse)
        } else {
          trayItemRoot.modelData.activate()
        }
      }
      onWheel: function(wheel) {
        trayItemRoot.modelData.scroll(wheel.angleDelta.y, false)
      }
    }

    readonly property bool tooltipHovered: visible && opacity > 0 && mouseArea.containsMouse
  }
}
