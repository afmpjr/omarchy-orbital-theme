import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.Ui
import "PowerModel.js" as PowerModel

// Wrapper around the built-in omarchy.power panel widget that keeps the panel,
// settings, and ShellIpc ("omarchy.power") alive at 0x0 on AC power and shows
// the bar icon only while discharging on battery.
BarWidget {
  id: root
  moduleName: "orbital.power"

  // Optional test-harness override ({ batteryPresent, onBattery }).
  property var powerStateOverride: null

  readonly property bool batteryPresent: powerStateOverride
    ? powerStateOverride.batteryPresent === true
    : !!(UPower.displayDevice && UPower.displayDevice.isPresent)

  readonly property bool onBattery: powerStateOverride
    ? PowerModel.isDischargingPowerState(powerStateOverride)
    : PowerModel.isDischargingPowerState({
        batteryPresent: batteryPresent,
        onBattery: UPower.onBattery === true
      })

  readonly property bool showOnlyOnBattery: setting("showOnlyOnBattery", true) !== false
  readonly property bool barVisible: PowerModel.shouldShowPowerInBar({
    batteryPresent: batteryPresent,
    onBattery: onBattery
  }, showOnlyOnBattery)

  readonly property string builtinPowerPath: {
    var base = Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
    return base.replace(/\/$/, "") + "/shell/plugins/panels/power/Panel.qml"
  }

  // Panel contract forwarded to Bar.findPanelWidget so shell summon/toggle works.
  readonly property bool opened: innerLoader.item ? innerLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: innerLoader.item ? innerLoader.item.popoutSwitchClosing === true : false

  function open() {
    if (innerLoader.item && typeof innerLoader.item.open === "function") innerLoader.item.open()
  }

  function close() {
    if (innerLoader.item && typeof innerLoader.item.close === "function") innerLoader.item.close()
  }

  function toggle() {
    if (innerLoader.item && typeof innerLoader.item.toggle === "function") innerLoader.item.toggle()
  }

  function closeForPopoutSwitch() {
    if (innerLoader.item && typeof innerLoader.item.closeForPopoutSwitch === "function") {
      innerLoader.item.closeForPopoutSwitch()
    } else {
      close()
    }
  }

  function syncInnerProps() {
    var target = innerLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("moduleName" in target) target.moduleName = root.moduleName
    if ("settings" in target) target.settings = root.settings
  }

  onBarChanged: syncInnerProps()
  onModuleNameChanged: syncInnerProps()
  onSettingsChanged: syncInnerProps()

  visible: barVisible
  implicitWidth: barVisible && innerLoader.item ? innerLoader.item.implicitWidth : 0
  implicitHeight: barVisible && innerLoader.item ? innerLoader.item.implicitHeight : 0

  Loader {
    id: innerLoader
    anchors.fill: parent
    active: true
    source: Qt.resolvedUrl("file://" + root.builtinPowerPath)
    onLoaded: {
      root.syncInnerProps()
      Qt.callLater(root.syncInnerProps)
    }
  }
}
