// Pure model for the orbital.indicators widget: which indicators exist, in what
// order, how each one is labelled and which of them belong in the bar itself.
// No QML types and no globals, so it runs under node for the tests.

// Controls the popup card offers. What the click really does decides the kind:
//   switch  instant and reversible (the live state confirms it);
//   action  opens another step (a menu, a terminal) or undoes one;
//   status  information only, nothing to click.
var KIND_SWITCH = "switch"
var KIND_ACTION = "action"
var KIND_STATUS = "status"

// Command that starts the dictation backend. Kept as data (never inlined in the
// UI logic) so it is shown, copied and run from one place. No sudo: it is a
// user service.
var VOICE_SERVICE_COMMAND = ["systemctl", "--user", "enable", "--now", "voxtype"]

// Wording of a switch that did not confirm in time.
var FAILURE_TURN_ON = "Couldn’t turn on."
var FAILURE_TURN_OFF = "Couldn’t turn off."
var FAILURE_FALLBACK_CAUSE = "The service didn’t answer."

// The indicators the widget ships, in their default order.
//   label            full name shown in the popup (never abbreviated);
//   kind             switch | action | status;
//   urgentWhenOn     being on is a risk (shown with a stripe and a warning glyph);
//   describe(state)  one plain sentence that follows the state;
//   actionLabel(s)   the button label of an `action` row;
//   closesWhen(s)    whether pressing the row, in state `s`, should close the
//                    card (only when it opens another step, or for focus);
//   failureCause     why a switch may not answer, in plain words;
//   hint / setup     for an indicator that can need setup: the command that
//                    fixes it, and an optional one-step button that runs it.
// `state` is { active, detail, count, busy, available, known } as reported by
// the live indicator.
var INDICATORS = [
  {
    id: "PasswordlessSudo", label: "Passwordless administrator access", kind: KIND_ACTION, urgentWhenOn: true,
    describe: function(state) { return state.active ? "Administrator tasks run without a password." : "Tasks ask for your password." },
    actionLabel: function(state) { return state.active ? "Turn off" : "Enable…" },
    closesWhen: function(state) { return !state.active }
  },
  {
    id: "ScreenRecording", label: "Screen recording", kind: KIND_ACTION, urgentWhenOn: false,
    describe: function(state) { return state.active ? "Recording your screen." : "Not recording." },
    actionLabel: function(state) { return state.active ? "Stop" : "Start…" },
    closesWhen: function(state) { return !state.active }
  },
  {
    id: "Dictation", label: "Dictation", kind: KIND_SWITCH, urgentWhenOn: false,
    describe: function(state) {
      if (state.available === false) return "Voice service is off."
      if (state.active && state.busy) return "Turning speech into text…"
      return state.active ? "Listening. Click to stop." : "Speak to type text."
    },
    actionLabel: function() { return "" },
    // The card takes keyboard focus; closing it hands focus back to the window
    // the dictated text must land in, in both directions.
    closesWhen: function() { return true },
    hint: VOICE_SERVICE_COMMAND.join(" "),
    setup: {
      label: "Start voice service",
      confirmLabel: "Confirm: starts a background service",
      runningLabel: "Starting…",
      command: VOICE_SERVICE_COMMAND,
      failure: "Couldn’t start the voice service."
    }
  },
  {
    id: "RemoteSession", label: "Remote session", kind: KIND_STATUS, urgentWhenOn: true,
    describe: function(state) {
      if (!state.active) return "Nobody is connected."
      var detail = String(state.detail || "").trim()
      if (detail === "") return "Connected from another computer."
      return /[.!?]$/.test(detail) ? detail : detail + "."
    },
    actionLabel: function() { return "" },
    closesWhen: function() { return false }
  },
  {
    id: "Reminder", label: "Reminder", kind: KIND_ACTION, urgentWhenOn: false,
    describe: function(state) {
      if (!state.active) return "No reminders queued."
      var count = Math.max(1, Math.floor(Number(state.count) || 0))
      return count === 1 ? "1 reminder queued." : count + " reminders queued."
    },
    actionLabel: function(state) { return state.active ? "View" : "Add…" },
    closesWhen: function() { return true }
  },
  {
    id: "NightLight", label: "Night light", kind: KIND_SWITCH, urgentWhenOn: false,
    describe: function(state) { return state.active ? "Warmer colors for the night." : "Screen colors are normal." },
    actionLabel: function() { return "" },
    closesWhen: function() { return false },
    failureCause: "The night-light service didn’t answer."
  },
  {
    id: "Dnd", label: "Do not disturb", kind: KIND_SWITCH, urgentWhenOn: false,
    describe: function(state) { return state.active ? "Notifications are silenced." : "Notifications show as usual." },
    actionLabel: function() { return "" },
    closesWhen: function() { return false },
    failureCause: "The notification service didn’t answer."
  },
  {
    id: "StayAwake", label: "Stay awake", kind: KIND_SWITCH, urgentWhenOn: false,
    describe: function(state) { return state.active ? "Screen won’t lock or sleep." : "Screen locks when idle." },
    actionLabel: function() { return "" },
    closesWhen: function() { return false },
    failureCause: "The idle service didn’t answer."
  }
]

// Nerd Font "toggle switch" (U+F0521) as a surrogate pair, which every JS engine
// reads the same way.
var TRIGGER_GLYPH = "󰔡"

function isPlainObject(value) {
  return value !== null && typeof value === "object" && !Array.isArray(value)
}

function entryId(entry) {
  if (typeof entry === "string") return entry
  if (isPlainObject(entry)) {
    var id = entry.id
    if (id !== undefined && id !== null && String(id) !== "") return String(id)
  }
  return ""
}

function definitionFor(id) {
  for (var i = 0; i < INDICATORS.length; i++) {
    if (INDICATORS[i].id === id) return INDICATORS[i]
  }
  return null
}

function defaultEntries() {
  return INDICATORS.map(function(definition) { return definition.id })
}

// The entries a widget instance shows, from its shell.json entry. Same keys as
// the built-in widget: `items` (or the older `indicators`), empty meaning all.
// Unknown ids (nothing to load) and repeats are dropped; an entry keeps its
// own settings object, which the indicator receives untouched.
function entriesFromSettings(settings) {
  var source = defaultEntries()
  var config = isPlainObject(settings) ? settings : {}
  if (config.items && typeof config.items.length === "number" && config.items.length > 0) source = config.items
  else if (config.indicators && typeof config.indicators.length === "number" && config.indicators.length > 0) source = config.indicators

  var result = []
  var seen = {}
  for (var i = 0; i < source.length; i++) {
    var id = entryId(source[i])
    if (id === "" || seen[id] === true || definitionFor(id) === null) continue
    seen[id] = true
    result.push(source[i])
  }
  return result
}

function entrySettings(entry) {
  if (!isPlainObject(entry)) return {}
  var copy = {}
  for (var key in entry) {
    if (key !== "id") copy[key] = entry[key]
  }
  return copy
}

// ---------------------------------------------------------------- rows

// Section order of the card, and the title of each section.
var GROUP_ORDER = ["on", "off", "setup", "loading"]
var GROUP_TITLES = { on: "On now", off: "Off", setup: "Needs setup", loading: "Checking…" }
var EMPTY_ON_TEXT = "Nothing is on right now."
var CHECKING_TEXT = "Checking…"
var STATUS_ONLY_TEXT = "Status only"

// Timing of a switch that waits for the live state to confirm it.
var PENDING_SPINNER_MS = 150
var PENDING_FAILURE_MS = 3000

// The group a row sits in right now (before any snapshot is applied).
function liveGroup(row) {
  if (!row.known) return "loading"
  if (!row.available) return "setup"
  return row.active ? "on" : "off"
}

// One row per configured indicator, in configured order. `states` maps an id to
// what the live indicator reports: { active, detail, count, busy, available,
// known, icon }. An id with no report yet is `known: false` (the card shows
// "Checking…", never a made-up "Off").
// `overlay` carries what only the card knows:
//   errors  { id: "text" }                    a switch that failed, or a setup that failed
//   pending { id: { expected, elapsed } }     a switch waiting for the live state
//   setup   { id: "confirm" | "running" }     the one-step "start the service" flow
function buildRows(entries, states, overlay) {
  var rows = []
  var reported = isPlainObject(states) ? states : {}
  var extra = isPlainObject(overlay) ? overlay : {}
  var errors = isPlainObject(extra.errors) ? extra.errors : {}
  var pending = isPlainObject(extra.pending) ? extra.pending : {}
  var setupPhase = isPlainObject(extra.setup) ? extra.setup : {}
  for (var i = 0; i < entries.length; i++) {
    var id = entryId(entries[i])
    var definition = definitionFor(id)
    if (definition === null) continue
    var hasState = isPlainObject(reported[id])
    var state = hasState ? reported[id] : {}
    var known = hasState && state.known !== false
    var available = state.available !== false
    var active = known && state.active === true
    var wait = isPlainObject(pending[id]) ? pending[id] : null
    var view = {
      active: active,
      detail: String(state.detail || ""),
      count: Number(state.count) || 0,
      busy: state.busy === true,
      available: available,
      known: known
    }
    var setupDefinition = definition.setup || null
    var phase = setupDefinition && !available ? String(setupPhase[id] || "") : ""
    var busy = view.busy || wait !== null || phase === "running"
    var spinner = view.busy || phase === "running"
      || (wait !== null && Number(wait.elapsed) >= PENDING_SPINNER_MS)
    var actionable = definition.kind !== KIND_STATUS && known
    rows.push({
      id: id,
      label: definition.label,
      icon: String(state.icon || ""),
      kind: definition.kind,
      known: known,
      available: available,
      active: active,
      // What the switch shows while it waits: where it was sent, not where it was.
      checked: wait !== null ? wait.expected === true : active,
      pending: wait !== null,
      busy: busy,
      spinner: spinner,
      urgent: active && definition.urgentWhenOn === true,
      error: String(errors[id] || ""),
      description: known ? definition.describe(view) : CHECKING_TEXT,
      actionLabel: known ? definition.actionLabel(view) : "",
      actionable: actionable,
      closesPopup: actionable && available ? definition.closesWhen(view) === true : false,
      hint: definition.hint || "",
      setupLabel: setupDefinition ? (phase === "confirm" ? setupDefinition.confirmLabel : phase === "running" ? setupDefinition.runningLabel : setupDefinition.label) : "",
      setupPhase: phase,
      hasSetup: setupDefinition !== null && !available,
      group: ""
    })
    rows[rows.length - 1].group = liveGroup(rows[rows.length - 1])
  }
  return rows
}

// The name a screen reader announces for a row (the description goes with it
// separately): a switch is its name (the checked state travels with it); a button
// is "<name>, <state>, <button label>"; a status is "<name>, status only".
function accessibleName(row) {
  var name = row.label
  if (!row.known) name += ", checking"
  else if (row.kind === KIND_STATUS) name += ", " + STATUS_ONLY_TEXT.toLowerCase()
  else if (!row.available) name += ", unavailable"
  else if (row.kind === KIND_ACTION) name += ", " + (row.active ? "on" : "off") + ", " + String(row.actionLabel).replace(/…$/, "")
  // Qt has no "busy" or "disabled" accessible state, so they travel in the name.
  if (row.busy) name += ", working"
  if (row.error) name += ", error: " + row.error
  return name
}

// Text of the failure shown on a row whose switch did not confirm.
function failureText(id, expected) {
  var definition = definitionFor(id)
  var cause = definition && definition.failureCause ? definition.failureCause : FAILURE_FALLBACK_CAUSE
  return (expected === true ? FAILURE_TURN_ON : FAILURE_TURN_OFF) + " " + cause
}

// Text of a setup command that failed (the first line of what it printed, kept short).
function setupFailureText(id, detail) {
  var definition = definitionFor(id)
  var base = definition && definition.setup ? definition.setup.failure : FAILURE_FALLBACK_CAUSE
  var line = String(detail || "").split("\n")[0].trim()
  if (line.length > 80) line = line.slice(0, 79) + "…"
  return line === "" ? base : base + " " + line
}

// Rows by id, for a delegate that must keep its identity while its data changes.
function rowMap(rows) {
  var map = {}
  for (var i = 0; i < rows.length; i++) map[rows[i].id] = rows[i]
  return map
}

// The indicators that stay in the bar: only the ones that are on. Everything
// else lives in the popup, so nothing in the bar appears or moves on hover.
function barIds(rows) {
  var ids = []
  for (var i = 0; i < rows.length; i++) {
    if (rows[i].active) ids.push(rows[i].id)
  }
  return ids
}

function activeCount(rows) {
  return barIds(rows).length
}

function triggerTooltip(rows, open) {
  if (open) return "Close indicators"
  var count = activeCount(rows)
  return count === 0 ? "Indicators" : "Indicators: " + count + " on"
}

// Header summary: "3 on" or "None on", and how many of the ones on are a risk.
function summary(rows) {
  var on = activeCount(rows)
  var urgent = 0
  for (var i = 0; i < rows.length; i++) {
    if (rows[i].urgent) urgent++
  }
  var text = on === 0 ? "None on" : on + " on"
  var accessible = text
  if (urgent > 0) accessible += ", " + urgent + (urgent === 1 ? " needs attention" : " need attention")
  return { text: text, on: on, urgentCount: urgent, accessibleText: accessible }
}

// ------------------------------------------------------ grouping (stable)

function groupSorter(rows) {
  var index = {}
  for (var i = 0; i < rows.length; i++) index[rows[i].id] = i
  return function(a, b) {
    var ra = rows[index[a]]
    var rb = rows[index[b]]
    // Inside "On now" a risk comes first, then the configured order.
    if (ra.group === "on" && rb.group === "on" && ra.urgent !== rb.urgent) return ra.urgent ? -1 : 1
    return index[a] - index[b]
  }
}

// Snapshot of which section each row belongs to, taken when the card opens and
// kept while it is open, so that switching a row never makes its neighbour slide
// under the pointer. `order` is the display order (section by section).
function snapshotGroups(rows) {
  var groupOf = {}
  var order = []
  var members = rows.map(function(row) { return { id: row.id, group: liveGroup(row), urgent: row.urgent } })
  var sorter = groupSorter(members)
  for (var g = 0; g < GROUP_ORDER.length; g++) {
    var ids = []
    for (var i = 0; i < members.length; i++) {
      if (members[i].group === GROUP_ORDER[g]) ids.push(members[i].id)
    }
    ids.sort(sorter)
    for (var j = 0; j < ids.length; j++) {
      groupOf[ids[j]] = GROUP_ORDER[g]
      order.push(ids[j])
    }
  }
  return { order: order, groupOf: groupOf }
}

// Called when an indicator stops being "Checking…" (and for a row the snapshot
// has never seen): it moves to its real section, everything else stays put.
// Returns the same object when nothing changes.
function refreshSnapshot(snapshot, rows) {
  if (!snapshot || !isPlainObject(snapshot.groupOf) || !Array.isArray(snapshot.order)) return snapshotGroups(rows)
  var present = {}
  var moved = []
  var groupOf = {}
  for (var key in snapshot.groupOf) groupOf[key] = snapshot.groupOf[key]
  for (var i = 0; i < rows.length; i++) {
    var id = rows[i].id
    present[id] = true
    var current = groupOf[id]
    if (current === undefined || (current === "loading" && liveGroup(rows[i]) !== "loading")) {
      groupOf[id] = liveGroup(rows[i])
      moved.push(id)
    }
  }
  var kept = snapshot.order.filter(function(id) { return present[id] === true && moved.indexOf(id) < 0 })
  if (moved.length === 0 && kept.length === snapshot.order.length) return snapshot
  var order = []
  for (var g = 0; g < GROUP_ORDER.length; g++) {
    var name = GROUP_ORDER[g]
    for (var k = 0; k < kept.length; k++) if (groupOf[kept[k]] === name) order.push(kept[k])
    for (var m = 0; m < moved.length; m++) if (groupOf[moved[m]] === name) order.push(moved[m])
  }
  return { order: order, groupOf: groupOf }
}

// The sections to draw, from the rows and the snapshot (a card that is closed,
// with no snapshot, groups by live state). "On now" is always there, with a note
// when empty; the other sections exist only while they have rows.
function displaySections(rows, snapshot) {
  var effective = snapshot && Array.isArray(snapshot.order) ? refreshSnapshot(snapshot, rows) : snapshotGroups(rows)
  var sections = []
  for (var g = 0; g < GROUP_ORDER.length; g++) {
    var name = GROUP_ORDER[g]
    var ids = effective.order.filter(function(id) { return effective.groupOf[id] === name })
    if (ids.length === 0 && name !== "on") continue
    sections.push({ key: name, title: GROUP_TITLES[name], count: ids.length, ids: ids, emptyText: ids.length === 0 ? EMPTY_ON_TEXT : "" })
  }
  return sections
}

function sectionCounts(rows, snapshot) {
  var counts = { on: 0, off: 0, setup: 0, loading: 0 }
  var sections = displaySections(rows, snapshot)
  for (var i = 0; i < sections.length; i++) counts[sections[i].key] = sections[i].count
  return counts
}

function sectionIds(sections) {
  var ids = []
  for (var i = 0; i < sections.length; i++) {
    for (var j = 0; j < sections[i].ids.length; j++) ids.push(sections[i].ids[j])
  }
  return ids
}

// ------------------------------------------------- pending switches (D7)

// A switch was pressed and is waiting for the live state to match `expected`.
// "pending" while it is still within the time allowed (the spinner only shows
// from PENDING_SPINNER_MS), "ok" once the state matches, "failed" if it never did.
function settle(expected, actual, elapsedMs) {
  if (Boolean(expected) === Boolean(actual)) return "ok"
  return Number(elapsedMs) >= PENDING_FAILURE_MS ? "failed" : "pending"
}

function spinnerVisible(elapsedMs) {
  return Number(elapsedMs) >= PENDING_SPINNER_MS
}

// -------------------------------------------------------- keyboard focus

function indexOfId(ids, id) {
  if (!Array.isArray(ids) || id === undefined || id === null || id === "") return -1
  return ids.indexOf(String(id))
}

// Keyboard navigation in the list. `key` is up/down/home/end; moves clamp at
// the ends. With nothing focused (index < 0) any key focuses the first row.
// Returns the new index, or -1 for an empty list.
function moveFocus(index, key, count) {
  var total = Math.max(0, Math.floor(Number(count) || 0))
  if (total === 0) return -1
  var from = Math.floor(Number(index))
  if (!isFinite(from) || from < 0) return 0
  from = Math.min(from, total - 1)
  switch (key) {
  case "up": return Math.max(0, from - 1)
  case "down": return Math.min(total - 1, from + 1)
  case "home": return 0
  case "end": return total - 1
  default: return from
  }
}

// Tab order wraps, unlike the arrow keys.
function tabFocus(index, count, backwards) {
  var total = Math.max(0, Math.floor(Number(count) || 0))
  if (total === 0) return -1
  var current = clampIndex(index, total)
  if (current < 0) return backwards ? total - 1 : 0
  return (current + (backwards ? total - 1 : 1)) % total
}

// Keep a focused index valid when rows come and go while the card is open.
function clampIndex(index, count) {
  var total = Math.max(0, Math.floor(Number(count) || 0))
  if (total === 0) return -1
  var value = Math.floor(Number(index))
  if (!isFinite(value) || value < 0) return -1
  return Math.min(value, total - 1)
}

// The id that gets the focus after `key` (up/down/home/end/tab/backtab), from
// the ids in display order. The focus follows the id, not a position: a section
// can change while the card is open. A focused id that has disappeared starts
// again from the top. Returns "" for an empty list.
function nextFocus(ids, currentId, key) {
  var total = Array.isArray(ids) ? ids.length : 0
  if (total === 0) return ""
  var index = indexOfId(ids, currentId)
  var target
  if (key === "tab") target = tabFocus(index, total, false)
  else if (key === "backtab") target = tabFocus(index, total, true)
  else target = moveFocus(index, key, total)
  return target < 0 ? "" : ids[target]
}

// New scroll offset that brings the rectangle [top, top + height) fully into a
// viewport of `viewHeight`, moving as little as possible.
function scrollOffsetForRect(contentY, viewHeight, top, height) {
  var start = Math.max(0, Number(top) || 0)
  var end = start + Math.max(1, Number(height) || 1)
  var view = Math.max(0, Number(viewHeight) || 0)
  var offset = Math.max(0, Number(contentY) || 0)
  if (start < offset) return start
  if (end > offset + view) return Math.max(0, end - view)
  return offset
}

function sanitizeInt(value, fallback, minimum, maximum) {
  var number = Math.floor(Number(value))
  if (!isFinite(number)) return fallback
  return Math.max(minimum, Math.min(maximum, number))
}

// Text never renders below `floor` pixels, whatever the theme's scale says.
function textPixels(base, floor) {
  var size = Math.round(Number(base))
  var minimum = Math.round(Number(floor))
  return Math.max(isFinite(size) ? size : 0, isFinite(minimum) ? minimum : 0)
}

// Line height as a multiple of the font size, for sizing a header or a pill.
var LINE_HEIGHT_FACTOR = 1.35

// The card floats as far from the bar as the bar floats from the screen edge,
// and never closer than `fallback`.
function popupGap(floatGap, fallback) {
  var gap = Number(floatGap)
  var minimum = Math.max(0, Number(fallback) || 0)
  if (!isFinite(gap) || gap <= 0) return minimum
  return Math.max(minimum, Math.round(gap))
}

// ------------------------------------------------------------ contrast
// WCAG 2.x. Colours are { r, g, b, a } with 0..1 channels, which is what a QML
// `color` exposes.
function channelLuminance(value) {
  var v = Math.max(0, Math.min(1, Number(value) || 0))
  return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
}

function relativeLuminance(color) {
  return 0.2126 * channelLuminance(color.r)
    + 0.7152 * channelLuminance(color.g)
    + 0.0722 * channelLuminance(color.b)
}

function contrastRatio(a, b) {
  var la = relativeLuminance(a)
  var lb = relativeLuminance(b)
  var hi = Math.max(la, lb)
  var lo = Math.min(la, lb)
  return (hi + 0.05) / (lo + 0.05)
}

function flatten(color, backdrop) {
  var alpha = color.a === undefined ? 1 : Math.max(0, Math.min(1, Number(color.a)))
  return {
    r: color.r * alpha + backdrop.r * (1 - alpha),
    g: color.g * alpha + backdrop.g * (1 - alpha),
    b: color.b * alpha + backdrop.b * (1 - alpha),
    a: 1
  }
}

// `top` painted over `base` (either may be translucent), as one colour.
function composeOver(top, base) {
  var ta = top.a === undefined ? 1 : Math.max(0, Math.min(1, Number(top.a)))
  var ba = base.a === undefined ? 1 : Math.max(0, Math.min(1, Number(base.a)))
  var alpha = ta + ba * (1 - ta)
  if (alpha <= 0) return { r: 0, g: 0, b: 0, a: 0 }
  return {
    r: (top.r * ta + base.r * ba * (1 - ta)) / alpha,
    g: (top.g * ta + base.g * ba * (1 - ta)) / alpha,
    b: (top.b * ta + base.b * ba * (1 - ta)) / alpha,
    a: alpha
  }
}

function withAlpha(color, alpha) {
  return { r: color.r, g: color.g, b: color.b, a: alpha }
}

// The card may be translucent over a wallpaper, so the real backdrop is
// unknown. Judge against both extremes (black and white behind it) and keep
// the worse ratio.
function worstCaseContrast(foreground, background) {
  var black = { r: 0, g: 0, b: 0, a: 1 }
  var white = { r: 1, g: 1, b: 1, a: 1 }
  var onBlack = flatten(background, black)
  var onWhite = flatten(background, white)
  return Math.min(
    contrastRatio(flatten(foreground, onBlack), onBlack),
    contrastRatio(flatten(foreground, onWhite), onWhite))
}

function worstOverAll(foreground, backgrounds) {
  var worst = Infinity
  for (var i = 0; i < backgrounds.length; i++) worst = Math.min(worst, worstCaseContrast(foreground, backgrounds[i]))
  return worst
}

// `preferred` if it already meets `minimum` against `background` (worst case),
// otherwise whichever of black or white does better. The last resort for text
// that has no tone worth keeping; `ensureContrast` is the one that keeps a hue.
function readableColor(preferred, background, minimum) {
  var need = minimum === undefined ? 4.5 : minimum
  if (worstCaseContrast(preferred, background) >= need) return preferred
  var dark = { r: 0, g: 0, b: 0, a: 1 }
  var light = { r: 1, g: 1, b: 1, a: 1 }
  return worstCaseContrast(dark, background) >= worstCaseContrast(light, background) ? dark : light
}

var CONTRAST_STEP = 0.04
var CONTRAST_STEPS = 25

// `fg` mixed toward `toward` (normally the theme's text colour) in 4% steps
// until it meets `minimum` on every background, so a red stays reddish instead
// of collapsing to black or white. `fg` itself if it already passes.
function ensureContrast(fg, backgrounds, minimum, toward) {
  var need = minimum === undefined ? 4.5 : minimum
  var surfaces = Array.isArray(backgrounds) ? backgrounds : [backgrounds]
  for (var step = 0; step <= CONTRAST_STEPS; step++) {
    var t = step * CONTRAST_STEP
    var mixed = {
      r: fg.r * (1 - t) + toward.r * t,
      g: fg.g * (1 - t) + toward.g * t,
      b: fg.b * (1 - t) + toward.b * t,
      a: 1
    }
    if (worstOverAll(mixed, surfaces) >= need) return mixed
  }
  return { r: toward.r, g: toward.g, b: toward.b, a: 1 }
}

// Alphas of the surfaces a row can have (text colour over the card).
var RAISED_ALPHA = 0.05
var HOVER_ALPHA = 0.10
var PRESSED_ALPHA = 0.16
var OUTLINE_ALPHA = 0.18
var HIGHLIGHT_ALPHA = 0.08
var ACCENT_TINT_ALPHA = 0.16
var URGENT_ROW_ALPHA = 0.12
var SECONDARY_ALPHA_FLOOR = 0.72
var SECONDARY_ALPHA_STEP = 0.04

// Every surface text can land on: the card, a raised (on) row, a hovered row, a
// pressed row. Translucent cards stay translucent; the worst case is judged later.
function popupSurfaces(card, text) {
  return [
    card,
    composeOver(withAlpha(text, RAISED_ALPHA), card),
    composeOver(withAlpha(text, HOVER_ALPHA), card),
    composeOver(withAlpha(text, PRESSED_ALPHA), card)
  ]
}

// Smallest alpha of the text colour, from the floor up in 4% steps, that is
// still AA (4.5) on every surface. A fixed alpha passes on a dark theme and
// fails on a light one whose text colour is a mid-tone.
function secondaryAlpha(text, surfaces) {
  var steps = Math.round((1 - SECONDARY_ALPHA_FLOOR) / SECONDARY_ALPHA_STEP)
  for (var step = 0; step <= steps; step++) {
    var alpha = Math.round((SECONDARY_ALPHA_FLOOR + step * SECONDARY_ALPHA_STEP) * 100) / 100
    if (worstOverAll(withAlpha(text, alpha), surfaces) >= 4.5) return alpha
  }
  return 1
}

// Everything the card derives from the theme's colours:
//   secondaryAlpha  alpha of the secondary text (AA everywhere);
//   urgentText      the risk colour as readable text (tone kept);
//   urgentGlyph     the risk colour as glyph/stripe (3:1), the theme's own if it passes;
//   accent          the accent as ring / switch track / glyph (3:1).
function derivePalette(card, text, accent, urgent) {
  var surfaces = popupSurfaces(card, text)
  var urgentRow = composeOver(withAlpha(urgent, URGENT_ROW_ALPHA), surfaces[1])
  var onUrgentRow = surfaces.concat([urgentRow])
  return {
    secondaryAlpha: secondaryAlpha(text, surfaces),
    urgentText: ensureContrast(urgent, onUrgentRow, 4.5, text),
    urgentGlyph: ensureContrast(urgent, onUrgentRow, 3, text),
    accent: ensureContrast(accent, surfaces, 3, text)
  }
}

if (typeof module !== "undefined") {
  module.exports = {
    INDICATORS: INDICATORS,
    KIND_SWITCH: KIND_SWITCH,
    KIND_ACTION: KIND_ACTION,
    KIND_STATUS: KIND_STATUS,
    VOICE_SERVICE_COMMAND: VOICE_SERVICE_COMMAND,
    GROUP_ORDER: GROUP_ORDER,
    GROUP_TITLES: GROUP_TITLES,
    EMPTY_ON_TEXT: EMPTY_ON_TEXT,
    CHECKING_TEXT: CHECKING_TEXT,
    STATUS_ONLY_TEXT: STATUS_ONLY_TEXT,
    PENDING_SPINNER_MS: PENDING_SPINNER_MS,
    PENDING_FAILURE_MS: PENDING_FAILURE_MS,
    TRIGGER_GLYPH: TRIGGER_GLYPH,
    entryId: entryId,
    definitionFor: definitionFor,
    defaultEntries: defaultEntries,
    entriesFromSettings: entriesFromSettings,
    entrySettings: entrySettings,
    liveGroup: liveGroup,
    buildRows: buildRows,
    rowMap: rowMap,
    accessibleName: accessibleName,
    failureText: failureText,
    setupFailureText: setupFailureText,
    barIds: barIds,
    activeCount: activeCount,
    triggerTooltip: triggerTooltip,
    summary: summary,
    snapshotGroups: snapshotGroups,
    refreshSnapshot: refreshSnapshot,
    displaySections: displaySections,
    sectionCounts: sectionCounts,
    sectionIds: sectionIds,
    settle: settle,
    spinnerVisible: spinnerVisible,
    indexOfId: indexOfId,
    moveFocus: moveFocus,
    tabFocus: tabFocus,
    clampIndex: clampIndex,
    nextFocus: nextFocus,
    scrollOffsetForRect: scrollOffsetForRect,
    sanitizeInt: sanitizeInt,
    popupGap: popupGap,
    LINE_HEIGHT_FACTOR: LINE_HEIGHT_FACTOR,
    textPixels: textPixels,
    RAISED_ALPHA: RAISED_ALPHA,
    HOVER_ALPHA: HOVER_ALPHA,
    PRESSED_ALPHA: PRESSED_ALPHA,
    OUTLINE_ALPHA: OUTLINE_ALPHA,
    HIGHLIGHT_ALPHA: HIGHLIGHT_ALPHA,
    ACCENT_TINT_ALPHA: ACCENT_TINT_ALPHA,
    URGENT_ROW_ALPHA: URGENT_ROW_ALPHA,
    contrastRatio: contrastRatio,
    worstCaseContrast: worstCaseContrast,
    composeOver: composeOver,
    readableColor: readableColor,
    ensureContrast: ensureContrast,
    popupSurfaces: popupSurfaces,
    secondaryAlpha: secondaryAlpha,
    derivePalette: derivePalette
  }
}
