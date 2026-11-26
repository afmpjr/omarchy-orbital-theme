// Headless harness for plugins/orbital.worldclock/WorldClock.qml, run by
// scripts/test-worldclock-qml.sh under a real quickshell with the real
// PluginShellApi, the way the host hands it to an installed overlay plugin.
//
// WC_HARNESS_MODE:
//   scoped (default)  the plugin gets the host's scoped PluginShellApi, which has
//                     no shellConfig, as for any installed plugin
//   hostconfig        the shell object does offer shellConfig; it must be used
import QtQuick
import Quickshell
import "services" as Services

ShellRoot {
  readonly property string mode: Quickshell.env("WC_HARNESS_MODE") || "scoped"

  Services.PluginShellApi { id: scopedShell; pluginId: "orbital.worldclock" }
  QtObject {
    id: hostShell
    property var shellConfig: ({ version: 1, plugins: [{ id: "orbital.worldclock", cities: [{ tz: "Asia/Tokyo", name: "Tokyo" }] }] })
  }

  Loader {
    id: loader
    asynchronous: true
    source: "plugins/orbital.worldclock/WorldClock.qml"
    // Same order as the host's panel loader: shell, then manifest, after load.
    onLoaded: {
      item.shell = mode === "hostconfig" ? hostShell : scopedShell
      item.manifest = { id: "orbital.worldclock" }
    }
  }

  Timer {
    interval: 2500
    running: true
    onTriggered: {
      var cities = loader.item ? loader.item.cities : null
      console.log("HARNESS_CITIES " + JSON.stringify(cities))
      Qt.quit()
    }
  }
}
