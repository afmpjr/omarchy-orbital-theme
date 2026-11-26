// Headless harness for plugins/orbital.lockscreen/Service.qml, run by
// scripts/test-lockscreen-qml.sh under a real quickshell with the real
// PluginShellApi, the way the host hands it to an installed service plugin.
//
// LS_HARNESS_MODE:
//   scoped (default)  the plugin gets the host's scoped PluginShellApi, which has
//                     no shellConfig, as for any installed plugin
//   hostconfig        the shell object does offer shellConfig; it must be used
//
// It prints the settings the service derived (HARNESS_STATE) and the entry the
// service hands to updateEntryInline when one setting changes (HARNESS_WRITE).
import QtQuick
import Quickshell
import "services" as Services
// Importing the plugin directory makes quickshell synthesise its qmldir, which is
// how Service.qml finds its sibling types (LockHost, UnlockLayer, ...).
import "plugins/orbital.lockscreen" as LockscreenPlugin

ShellRoot {
  readonly property string mode: Quickshell.env("LS_HARNESS_MODE") || "scoped"
  property var written: null

  Services.PluginShellApi {
    id: scopedShell
    pluginId: "orbital.lockscreen"
    _updateSettings: function(id, settings) { written = settings; return true }
  }
  QtObject {
    id: hostShell
    property var shellConfig: ({ version: 1, plugins: [{ id: "orbital.lockscreen", design: "from-host", avatar: "/host/avatar.png" }] })
    function updateEntryInline(id, settings) { written = settings; return true }
  }

  Loader {
    id: loader
    asynchronous: true
    source: "plugins/orbital.lockscreen/Service.qml"
    // Same order as the host's service loader: shell, then manifest, after creation.
    onLoaded: {
      item.shell = mode === "hostconfig" ? hostShell : scopedShell
      item.manifest = { id: "orbital.lockscreen" }
    }
  }

  Timer {
    interval: 2500
    running: true
    onTriggered: {
      var s = loader.item
      if (!s) { console.log("HARNESS_STATE null"); Qt.quit(); return }
      console.log("HARNESS_STATE " + JSON.stringify({
        design: s.designId, inputMonitor: s.inputMonitor, unlock: s.unlockAnimation,
        unlockMs: s.unlockDuration, avatar: s.avatarPath, video: s.videoPath,
        sting: s.stingPath, stingVolume: s.stingVolume, clipSpeed: s.clipSpeed,
        clipWallpaper: s.clipWallpaper, boot: s.bootSetting, bootResync: s.bootResync,
        bootClipSeconds: s.bootClipSeconds, bootRotation: s.bootRotation
      }))
      s.setClipSpeed(3)
      console.log("HARNESS_WRITE " + JSON.stringify(written))
      Qt.quit()
    }
  }
}
