// Headless harness for plugins/orbital.bar, run by scripts/test-bar-qml.sh under a real
// quickshell with the real PluginShellApi, the way the host hands it to an installed
// bar plugin (configureBar() in the host shell.qml sets bar.shell to that scoped object).
//
// BAR_HARNESS_MODE:
//   scoped (default)  the bar gets the host's scoped PluginShellApi. Its summon/hide/
//                     toggle callbacks are the ones the host closes over; here they just
//                     record the call and accept it. It has no registerBar, openMenu or
//                     openPanel, as for any installed plugin.
//   refused           same, but the host refuses every summon/toggle (disabled target,
//                     or a bar-widget panel the bar does not host): nothing may throw.
//   full              the shell object is the complete host shell of a first-party
//                     plugin and offers registerBar/openMenu/openPanel: those are used.
//
// It prints what the bar asked of the shell (HARNESS_CALLS) and any TypeError the
// handlers raised (HARNESS_ERRORS is read from the log by the script, not printed here).
import QtQuick
import QtQuick.Controls
import Quickshell
import "services" as Services

ShellRoot {
  readonly property string mode: Quickshell.env("BAR_HARNESS_MODE") || "scoped"
  property var calls: []

  function record(entry) { calls = calls.concat([entry]) }

  Services.PluginShellApi {
    id: scopedShell
    pluginId: "orbital.bar"
    _summon: function(id, payload) { record(["summon", id, payload]); return mode !== "refused" }
    _hide: function(id) { record(["hide", id]); return mode !== "refused" }
    _toggle: function(id, payload) { record(["toggle", id, payload]); return mode !== "refused" }
  }

  QtObject {
    id: fullShell
    function registerBar(bar) { record(["registerBar", bar ? "bar" : "null"]) }
    function openMenu(name) { record(["openMenu", name]) }
    function openPanel(name) { record(["openPanel", name]) }
    function summon(id, payload) { record(["summon", id, payload]); return true }
    function toggle(id, payload) { record(["toggle", id, payload]); return true }
  }

  readonly property var shellUnderTest: mode === "full" ? fullShell : scopedShell

  // What the widgets see as `bar`: the bar window carries the injected shell.
  QtObject {
    id: fakeBar
    property var shell: shellUnderTest
  }

  Item { id: stage }

  function walk(object, visit, seen) {
    if (!object || seen.indexOf(object) !== -1) return
    seen.push(object)
    visit(object)
    var kids = []
    if (object.children) for (var i = 0; i < object.children.length; i++) kids.push(object.children[i])
    if (object.data) for (var j = 0; j < object.data.length; j++) kids.push(object.data[j])
    if (object.item) kids.push(object.item)
    for (var k = 0; k < kids.length; k++) walk(kids[k], visit, seen)
  }

  function find(root, predicate) {
    var hits = []
    walk(root, function(o) { if (predicate(o)) hits.push(o) }, [])
    return hits
  }

  function create(url, properties) {
    var component = Qt.createComponent(url, Component.PreferSynchronous)
    if (component.status !== Component.Ready) {
      console.log("HARNESS_LOADERROR " + url + " " + component.errorString())
      return null
    }
    return component.createObject(stage, properties)
  }

  function isMenu(o) { return o.popup !== undefined && o.itemAt !== undefined }

  function clickAvatarSettings(root) {
    var menus = find(root, isMenu)
    if (menus.length === 0) { console.log("HARNESS_NOMENU"); return }
    // Settings is the first entry of the avatar menu.
    menus[0].itemAt(0).triggered()
  }

  Timer {
    interval: 1500
    running: true
    onTriggered: {
      // 1. The bar window itself, created with the shell already injected (registerBar
      // path) and then handed the shell the way the host does after loading it.
      var bar = create("plugins/orbital.bar/Bar.qml", { shell: shellUnderTest })
      console.log("HARNESS_BARLOADED " + (bar !== null))
      var afterCreate = calls.length
      if (bar) clickAvatarSettings(bar)

      // 2. The widgets of the plugin, each with the shell on their bar.
      var controls = create("plugins/orbital.bar/widgets/SystemControls.qml", { bar: fakeBar })
      var buttons = find(controls, function(o) { return o.icon !== undefined && o.clicked !== undefined && o.icon !== "" })
      buttons.forEach(function(b) { b.clicked() })
      var clock = create("plugins/orbital.bar/widgets/Clock.qml", { bar: fakeBar })
      find(clock, function(o) { return o.cursorShape !== undefined && o.clicked !== undefined }).forEach(function(m) { m.clicked(null) })
      var avatar = create("plugins/orbital.bar/widgets/AvatarWidget.qml", { bar: fakeBar })
      clickAvatarSettings(avatar)

      console.log("HARNESS_BUTTONS " + buttons.length)
      console.log("HARNESS_CALLS " + JSON.stringify(calls))
      Qt.quit()
    }
  }
}
