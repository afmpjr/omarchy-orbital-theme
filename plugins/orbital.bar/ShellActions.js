.pragma library

// How orbital.bar talks to the shell.
//
// A bar installed as a plugin does not get the host shell, only the scoped PluginShellApi
// (pluginId, appLibrary, bar, barConfig, idleConfig, summon, hide, toggle, isPluginOpen,
// updateEntryInline, mutateShellConfig). That API has no registerBar, openMenu or openPanel:
//
//   - registerBar: the host already sets shell.bar to the loaded bar (configureBar), so there
//     is nothing to register.
//   - openMenu / openPanel: a menu or panel is a plugin, opened by id with summon/toggle.
//     Menus are overlay/menu plugins and open directly. Audio, network, Bluetooth and the
//     calendar are bar-widget panels, which only open while the bar hosts that widget and
//     implements summonBarWidget; orbital.bar hosts none, so the host refuses them and the
//     click is a quiet no-op (the host logs "no live bar widget").
//
// Every function feature-detects, so a full shell that still offers the legacy members keeps
// working, and none of them throws when the shell is null or refuses.

// First entry that the shell accepts wins; the Omarchy menu is the fallback for settings
// when the Orbital settings overlay is not enabled.
var MENUS = {
    settings: [
        { id: "orbital.settings", payload: {} },
        { id: "omarchy.menu", payload: { menu: "setup" } }
    ],
    power: [
        { id: "omarchy.menu", payload: { menu: "system" } }
    ]
}

var PANELS = {
    audio: "omarchy.audio",
    network: "omarchy.network",
    bluetooth: "omarchy.bluetooth",
    calendar: "omarchy.clock"
}

function has(shell, member) {
    return !!shell && typeof shell[member] === "function"
}

function registerBar(shell, bar) {
    if (!has(shell, "registerBar")) return false
    shell.registerBar(bar)
    return true
}

function openMenu(shell, name) {
    if (has(shell, "openMenu")) {
        shell.openMenu(name)
        return true
    }
    var targets = MENUS[name] || []
    if (!has(shell, "summon")) return false
    for (var i = 0; i < targets.length; i++) {
        if (shell.summon(targets[i].id, JSON.stringify(targets[i].payload)) === true) return true
    }
    return false
}

function openPanel(shell, name) {
    if (has(shell, "openPanel")) {
        shell.openPanel(name)
        return true
    }
    var id = PANELS[name]
    if (!id || !has(shell, "toggle")) return false
    return shell.toggle(id, "") === true
}
