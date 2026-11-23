// WorkspacesModel.js — pure reconciliation logic for orbital.workspaces.
//
// Everything the chips show (occupied, focused, which windows to draw) is
// derived here from ONE consistent snapshot of Hyprland's own IPC answers:
// `hyprctl monitors`, `workspaces` and `clients`, fetched together. No
// Quickshell model objects are consulted, because those are event-driven
// caches that can silently keep a destroyed workspace or a closed window after
// a single lost event (the bug this module exists to prevent).
//
// The file is deliberately free of QML and Qt APIs so it runs unchanged under
// QML (`import "WorkspacesModel.js" as WorkspacesModel`) and Node (tests).

var PERSISTENT_WORKSPACE_IDS = [1, 2, 3, 4, 5]
var MAX_WORKSPACE_ID = 10

// Hyprland raw event names (prefixes) that can change what the chips show.
// Matching by prefix covers both the classic and the `v2` variants.
var RELEVANT_EVENT_PREFIXES = [
  "openwindow",
  "closewindow",
  "movewindow",
  "workspace",
  "createworkspace",
  "destroyworkspace",
  "moveworkspace",
  "renameworkspace",
  "changeworkspaceid",
  "focusedmon",
  "monitoradded",
  "monitorremoved",
  "activespecial",
  "configreloaded"
]

function isRelevantEvent(name) {
  var eventName = String(name || "")
  if (eventName.length === 0) return false
  for (var i = 0; i < RELEVANT_EVENT_PREFIXES.length; i++) {
    if (eventName.indexOf(RELEVANT_EVENT_PREFIXES[i]) === 0) return true
  }
  return false
}

// Splits the concatenated JSON documents `hyprctl --batch` prints (one per
// request, separated by blank lines) into their raw texts. String-aware, so
// braces inside window titles cannot confuse it.
function splitJsonDocuments(text) {
  var source = String(text || "")
  var documents = []
  var depth = 0
  var inString = false
  var escaped = false
  var start = -1
  for (var i = 0; i < source.length; i++) {
    var character = source.charAt(i)
    if (inString) {
      if (escaped) escaped = false
      else if (character === "\\") escaped = true
      else if (character === "\"") inString = false
      continue
    }
    if (character === "\"") {
      inString = true
    } else if (character === "[" || character === "{") {
      if (depth === 0) start = i
      depth++
    } else if (character === "]" || character === "}") {
      depth--
      if (depth === 0 && start >= 0) {
        documents.push(source.slice(start, i + 1))
        start = -1
      }
      if (depth < 0) depth = 0
    }
  }
  return documents
}

// Parses the batch output into {monitors, workspaces, clients}, or null when
// it is not exactly the three arrays we asked for (partial or garbled output
// must never be mistaken for "everything was closed").
function parseSnapshot(text) {
  var documents = splitJsonDocuments(text)
  if (documents.length !== 3) return null
  try {
    var monitors = JSON.parse(documents[0])
    var workspaces = JSON.parse(documents[1])
    var clients = JSON.parse(documents[2])
    if (!Array.isArray(monitors) || !Array.isArray(workspaces) || !Array.isArray(clients)) return null
    return { monitors: monitors, workspaces: workspaces, clients: clients }
  } catch (error) {
    return null
  }
}

function isSpecialWorkspace(workspace) {
  if (!workspace) return true
  var id = Number(workspace.id)
  if (!(id > 0)) return true
  return String(workspace.name || "").indexOf("special:") === 0
}

// A client is drawable when Hyprland says it is mapped, not hidden and has a
// real size — the same filter the widget has always used.
function isDrawableClient(client) {
  if (!client || typeof client !== "object") return false
  if (client.hidden || client.mapped === false) return false
  if (!client.at || !client.size) return false
  if (!(client.size[0] > 0) || !(client.size[1] > 0)) return false
  return true
}

// The single focused workspace id: the active workspace of the focused
// monitor. Falls back to the first monitor reporting an active workspace when
// none is flagged focused. Returns -1 when nothing valid is active.
function focusedWorkspaceId(monitors) {
  var list = Array.isArray(monitors) ? monitors : []
  var candidate = null
  for (var i = 0; i < list.length; i++) {
    var monitor = list[i]
    if (!monitor || monitor.disabled || !monitor.activeWorkspace) continue
    if (monitor.focused) { candidate = monitor; break }
    if (candidate === null) candidate = monitor
  }
  if (candidate === null) return -1
  var id = Number(candidate.activeWorkspace.id)
  return id > 0 ? id : -1
}

// Ids of the chips to show: the persistent set plus any real, regular
// workspace Hyprland currently lists (up to MAX_WORKSPACE_ID), sorted.
function chipIds(snapshot) {
  var ids = PERSISTENT_WORKSPACE_IDS.slice()
  var workspaces = (snapshot && snapshot.workspaces) || []
  for (var i = 0; i < workspaces.length; i++) {
    var workspace = workspaces[i]
    if (isSpecialWorkspace(workspace)) continue
    var id = Number(workspace.id)
    if (id <= MAX_WORKSPACE_ID && ids.indexOf(id) === -1) ids.push(id)
  }
  ids.sort(function(a, b) { return a - b })
  return ids
}

// Reconciles a snapshot into the state of every chip.
//
//   chips[id] = { id, exists, occupied, focused, windows }
//
// Rules:
//  * special workspaces (scratchpad, ids <= 0) never produce a chip and their
//    windows are ignored;
//  * a workspace Hyprland no longer lists has `exists: false`, no windows and
//    no focus, whatever stale references other data may still carry (a
//    persistent chip 1-5 is still drawn, but empty);
//  * exactly one chip can be focused — the focused monitor's active workspace
//    — and only if that workspace exists.
function reconcile(snapshot) {
  var safe = snapshot || {}
  var existing = {}
  var workspaces = Array.isArray(safe.workspaces) ? safe.workspaces : []
  for (var w = 0; w < workspaces.length; w++) {
    if (!isSpecialWorkspace(workspaces[w])) existing[Number(workspaces[w].id)] = true
  }

  var focusedId = focusedWorkspaceId(safe.monitors)
  // Hyprland creates the active workspace on demand and may list it a beat
  // later than the monitor reports it; the monitor is the authority on focus.
  if (focusedId > 0) existing[focusedId] = true

  var ids = chipIds(safe)
  var chips = {}
  for (var i = 0; i < ids.length; i++) {
    chips[ids[i]] = {
      id: ids[i],
      exists: existing[ids[i]] === true,
      occupied: false,
      focused: false,
      windows: []
    }
  }

  var clients = Array.isArray(safe.clients) ? safe.clients : []
  for (var c = 0; c < clients.length; c++) {
    var client = clients[c]
    if (!isDrawableClient(client) || !client.workspace) continue
    var chip = chips[Number(client.workspace.id)]
    if (!chip || !chip.exists) continue
    chip.windows.push(client)
  }

  var order = []
  for (var k = 0; k < ids.length; k++) {
    var entry = chips[ids[k]]
    entry.occupied = entry.windows.length > 0
    entry.focused = entry.exists && ids[k] === focusedId
    entry.signature = chipSignature(entry)
    order.push(entry)
  }

  return { ids: ids, chips: chips, order: order, focusedId: focusedId }
}

// Compact text describing everything one chip draws. Comparing signatures
// tells the widget whether to touch its bindings at all, so the 500 ms
// geometry poll does not rebuild every miniature on every tick.
function chipSignature(chip) {
  var windows = []
  for (var w = 0; w < chip.windows.length; w++) {
    var client = chip.windows[w]
    windows.push([
      client.address || "",
      client.class || "",
      client.at[0], client.at[1],
      client.size[0], client.size[1]
    ].join(","))
  }
  return chip.id + ":" + (chip.exists ? "e" : "-") + (chip.focused ? "f" : "-") + "[" + windows.join(";") + "]"
}

// Order-stable signature of the whole pager (every chip, in order).
function signature(model) {
  var parts = []
  for (var i = 0; i < model.order.length; i++) parts.push(model.order[i].signature)
  return parts.join("|")
}

// Differences between the snapshot (truth) and what Quickshell's cached
// Hyprland model currently claims. Used only to log drift and to decide that a
// refresh of the shared model is worth requesting; never to drive the chips.
//
//   hyprlandView = { workspaceIds: [..], focusedId: n, toplevelCount: n }
function detectDrift(model, snapshot, hyprlandView) {
  var drift = []
  var view = hyprlandView || {}
  var truth = {}
  var workspaces = (snapshot && snapshot.workspaces) || []
  for (var i = 0; i < workspaces.length; i++) {
    if (!isSpecialWorkspace(workspaces[i])) truth[Number(workspaces[i].id)] = true
  }
  var cached = {}
  var cachedIds = view.workspaceIds || []
  for (var j = 0; j < cachedIds.length; j++) {
    if (cachedIds[j] > 0) cached[cachedIds[j]] = true
  }
  var id
  for (id in cached) {
    if (!truth[id]) drift.push("cache lists destroyed workspace " + id)
  }
  for (id in truth) {
    if (!cached[id]) drift.push("cache is missing workspace " + id)
  }
  // A non-positive cached focus is a special workspace (or none): it is never
  // a chip, so it is not drift.
  if (view.focusedId > 0 && view.focusedId !== model.focusedId) {
    drift.push("cache focus " + view.focusedId + " != actual " + model.focusedId)
  }
  return drift
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    PERSISTENT_WORKSPACE_IDS: PERSISTENT_WORKSPACE_IDS,
    MAX_WORKSPACE_ID: MAX_WORKSPACE_ID,
    isRelevantEvent: isRelevantEvent,
    splitJsonDocuments: splitJsonDocuments,
    parseSnapshot: parseSnapshot,
    isSpecialWorkspace: isSpecialWorkspace,
    isDrawableClient: isDrawableClient,
    focusedWorkspaceId: focusedWorkspaceId,
    chipIds: chipIds,
    reconcile: reconcile,
    chipSignature: chipSignature,
    signature: signature,
    detectDrift: detectDrift
  }
}
