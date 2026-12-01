// QML property bindings and Repeater modelData bridge JSON arrays as Qt
// sequence proxies (e.g. V4Sequence / QVariantList) where Array.isArray() is
// false. Convert array-like sequence objects (excluding strings, functions and
// plain objects) into genuine JS arrays.
function isArrayLike(value) {
  if (!value || typeof value !== "object") return false
  if (Array.isArray(value) || value instanceof Array) return true
  if (typeof value.length !== "number" || value.length < 0 || !isFinite(value.length)) return false
  var tag = Object.prototype.toString.call(value)
  return tag !== "[object Object]" && tag !== "[object Function]"
}

function toArray(value) {
  if (!isArrayLike(value)) return null
  var out = []
  for (var i = 0; i < value.length; i++) out.push(value[i])
  return out
}

function asArray(value) {
  return toArray(value) || []
}

function clonePlainValue(value) {
  var list = toArray(value)
  if (list) {
    var arr = []
    for (var i = 0; i < list.length; i++) arr.push(clonePlainValue(list[i]))
    return arr
  }
  if (value && typeof value === "object") {
    var obj = {}
    for (var key in value) obj[key] = clonePlainValue(value[key])
    return obj
  }
  return value
}

function text(value) {
  return String(value || "").toLowerCase()
}

function itemNamed(item, name) {
  if (!item) return false
  return text(item.id).indexOf(name) !== -1
    || text(item.title).indexOf(name) !== -1
    || text(item.tooltipTitle).indexOf(name) !== -1
}

function entryId(entry) {
  if (typeof entry === "string") return entry
  if (entry && typeof entry === "object") {
    var id = entry.id
    if (id !== undefined && id !== null && String(id) !== "") return String(id)
  }
  return ""
}

function layoutHasWidget(layout, id) {
  var sections = ["left", "center", "right"]
  for (var s = 0; s < sections.length; s++) {
    var entries = toArray(layout && layout[sections[s]])
    if (!entries) continue
    for (var i = 0; i < entries.length; i++) {
      if (entryId(entries[i]) === id) return true
    }
  }
  return false
}

// LocalSend's item shows no state, offers only Open and Quit, and its primary
// click is a no-op, so Share > Receive is the whole surface. Hiding it by hand
// doesn't stick either: LocalSend picks a fresh tray id every launch.
function ownedByOmarchy(item, layout) {
  return itemNamed(item, "localsend")
    || (layoutHasWidget(layout, "omarchy.dropbox") && itemNamed(item, "dropbox"))
}

// ---------------------------------------------------------------------------
// Drawer popup model. Everything below is pure (no QML types, no globals) so
// the grid, keyboard, ordering and contrast rules can be tested under node.
// ---------------------------------------------------------------------------

// Name shown for a tray item (tooltip, popup caption, manage list). Tray
// applications set these over StatusNotifierItem, so every field may be
// missing, empty or whitespace-only.
function displayName(item) {
  if (!item) return "Unknown"
  var candidates = [item.tooltipTitle, item.title]
  for (var i = 0; i < candidates.length; i++) {
    var value = String(candidates[i] || "").trim()
    if (value) return value
  }
  var id = String(item.id || "").trim()
  var slash = id.lastIndexOf("/")
  var tail = slash !== -1 ? id.substring(slash + 1) : id
  return tail || "Unknown"
}

// "hidden" wins over "pinned"; anything else lives in the drawer.
function classify(id, pinnedIds, hiddenIds) {
  var key = String(id || "")
  var hidden = toArray(hiddenIds)
  if (hidden && hidden.indexOf(key) !== -1) return "hidden"
  var pinned = toArray(pinnedIds)
  if (pinned && pinned.indexOf(key) !== -1) return "pinned"
  return "drawer"
}

// Tray applications re-register in whatever order they start, so the raw
// SystemTray order makes drawer icons jump between sessions. Sort by name
// (case-insensitive), then by id, so a given set of apps always lays out the
// same. Returns a new array; the input is left alone.
function sortDrawerItems(items) {
  var list = asArray(items)
  return list
    .map(function(item, position) { return { item: item, position: position } })
    .sort(function(a, b) {
      var an = displayName(a.item).toLowerCase()
      var bn = displayName(b.item).toLowerCase()
      if (an < bn) return -1
      if (an > bn) return 1
      var ai = String(a.item && a.item.id || "")
      var bi = String(b.item && b.item.id || "")
      if (ai < bi) return -1
      if (ai > bi) return 1
      return a.position - b.position
    })
    .map(function(entry) { return entry.item })
}

// Pinned icons keep the order the user pinned them in; icons whose id is not
// in the list (cannot happen via classify, but be total) go last, stable.
function sortPinnedItems(items, pinnedIds) {
  var list = asArray(items)
  var order = asArray(pinnedIds)
  function rank(item) {
    var at = order.indexOf(String(item && item.id || ""))
    return at === -1 ? order.length : at
  }
  return list
    .map(function(item, position) { return { item: item, position: position } })
    .sort(function(a, b) { return rank(a.item) - rank(b.item) || a.position - b.position })
    .map(function(entry) { return entry.item })
}

// A column count from user settings: integer within [minimum, maximum],
// otherwise the fallback.
function sanitizeColumns(value, fallback, minimum, maximum) {
  var lo = minimum === undefined ? 1 : minimum
  var hi = maximum === undefined ? 8 : maximum
  var parsed = Math.floor(Number(value))
  if (!isFinite(parsed)) return fallback
  return Math.max(lo, Math.min(hi, parsed))
}

// Grid geometry for `count` cells. Never wider than needed (3 icons in a
// 5-column drawer make a 3-column card), never taller than maxRows (extra rows
// scroll).
function gridLayout(count, options) {
  var total = Math.max(0, Math.floor(Number(count) || 0))
  var o = options || {}
  var cell = Math.max(1, Number(o.cell) || 1)
  var gap = Math.max(0, Number(o.gap) || 0)
  var maxColumns = Math.max(1, Math.floor(Number(o.columns) || 1))
  var maxRows = Math.max(1, Math.floor(Number(o.maxRows) || 1))
  var columns = Math.max(1, Math.min(maxColumns, total))
  var rows = total === 0 ? 0 : Math.ceil(total / columns)
  var visibleRows = Math.min(rows, maxRows)
  return {
    columns: columns,
    rows: rows,
    visibleRows: visibleRows,
    scrolls: rows > visibleRows,
    width: columns * cell + (columns - 1) * gap,
    height: visibleRows === 0 ? 0 : visibleRows * cell + (visibleRows - 1) * gap,
    contentHeight: rows === 0 ? 0 : rows * cell + (rows - 1) * gap
  }
}

// Icon edge length for a cell: a share of the cell, but never below `floor`
// (small panels used to shrink tray icons to unreadable 12px) and never above
// the cell itself.
function iconSize(cell, ratio, floor) {
  var c = Math.max(1, Number(cell) || 1)
  var wanted = Math.round(c * (Number(ratio) || 0))
  return Math.min(c, Math.max(Math.floor(Number(floor) || 0), wanted))
}

// Distance between the card and the bar. The bar floats `floatGap` px off the
// screen edge, so using the same figure keeps the card as far from the bar as
// the bar is from the edge (and follows the "no gaps" toggle down to the
// fallback). `fallback` is the shell's own popup margin.
function popupGap(floatGap, fallback) {
  var gap = Number(floatGap)
  var minimum = Math.max(0, Number(fallback) || 0)
  if (!isFinite(gap) || gap <= 0) return minimum
  return Math.max(minimum, Math.round(gap))
}

// ---------------------------------------------------------------------------
// Groups. The StatusNotifier protocol gives each item a status: Passive (idle,
// nothing to report), Active, or NeedsAttention. The card shows Active first
// (attention items among them, with a badge) and Idle under its own label.
// ---------------------------------------------------------------------------
var STATUS_PASSIVE = 0
var STATUS_ACTIVE = 1
var STATUS_NEEDS_ATTENTION = 2

function isIdle(item) {
  return !!item && Number(item.status) === STATUS_PASSIVE
}

function needsAttention(item) {
  return !!item && Number(item.status) === STATUS_NEEDS_ATTENTION
}

// { active, idle }: each sorted by name (sortDrawerItems), input untouched.
function groupItems(items) {
  var sorted = sortDrawerItems(items)
  return {
    active: sorted.filter(function(item) { return !isIdle(item) }),
    idle: sorted.filter(isIdle)
  }
}

// What an application says about itself comes over the bus and may carry markup:
// shown as plain, one-line text.
function plainText(value) {
  return String(value === undefined || value === null ? "" : value)
    .replace(/<[^>]*>/g, " ")
    .replace(/\s+/g, " ")
    .trim()
}

// The state line under the name. What the application declares (for example
// "Sync paused: sign in again") wins; otherwise a plain default per status.
function statusLabel(item) {
  var declared = plainText(item && item.tooltipDescription)
  if (declared) return declared
  if (isIdle(item)) return "Idle · nothing to report"
  if (needsAttention(item)) return "Needs attention · right-click for menu"
  return "Active · right-click for menu"
}

// "<name>, <state>": what a screen reader says for a cell. Colour is never the
// only cue, so the state is spelled out.
function accessibleName(item) {
  var state = isIdle(item) ? "idle" : needsAttention(item) ? "needs attention" : "active"
  return displayName(item) + ", " + state
}

function summaryText(count) {
  var total = Math.max(0, Math.floor(Number(count) || 0))
  if (total === 0) return "No icons"
  return total === 1 ? "1 icon" : total + " icons"
}

var CAPTION_HINT = "Hover or focus for the name."

// The fixed legend at the bottom of the card: the name and the state of the icon
// under the pointer or keyboard focus, or a summary when there is none.
function caption(item, count) {
  if (item) return { name: displayName(item), state: statusLabel(item), idle: false }
  return { name: summaryText(count), state: CAPTION_HINT, idle: true }
}

// ---------------------------------------------------------------------------
// Quick access items (collapsed bar controls moved into the tray drawer) and
// live state rules for conditional bar widgets (Power on AC, Doctor healthy).
// ---------------------------------------------------------------------------
var LOCALE_OVERRIDE_ENV = "ORBITAL_LANG"
var QUICK_ACCESS_FOCUS_PREFIX = "qa:"

var QUICK_ACCESS_I18N = {
  en: {
    sectionTitle: "Quick access",
    shortcutSingular: "1 shortcut",
    shortcutPlural: "%d shortcuts",
    items: {
      bluetooth: { label: "Bluetooth", description: "Manage Bluetooth devices" },
      settings: { label: "Settings", description: "Open Omarchy settings" },
      plugins: { label: "Plugins", description: "Manage installed plugins" },
      worldClock: { label: "World clock", description: "View world times" },
      power: { label: "Power", description: "Battery and power profile" },
      doctor: { label: "System health", description: "Open system diagnostics" }
    }
  },
  pt: {
    sectionTitle: "Acesso rápido",
    shortcutSingular: "1 atalho",
    shortcutPlural: "%d atalhos",
    items: {
      bluetooth: { label: "Bluetooth", description: "Gerenciar dispositivos Bluetooth" },
      settings: { label: "Configurações", description: "Abrir configurações do Omarchy" },
      plugins: { label: "Plugins", description: "Gerenciar plugins instalados" },
      worldClock: { label: "Relógio mundial", description: "Ver fusos horários" },
      power: { label: "Energia", description: "Bateria e perfil de energia" },
      doctor: { label: "Saúde do sistema", description: "Abrir diagnóstico do sistema" }
    }
  }
}

var DEFAULT_QUICK_ACCESS_ITEMS = [
  {
    id: "omarchy.bluetooth",
    labelKey: "bluetooth",
    glyph: "\udb80\udcaf",
    ipcTarget: "omarchy.bluetooth",
    ipcMethod: "toggle",
    hostInTray: true,
    showWhen: "always"
  },
  {
    id: "io.github.twiking.omasettings",
    labelKey: "settings",
    glyph: "\uf013",
    ipcTarget: "omasettings",
    ipcMethod: "toggle",
    hostInTray: false,
    showWhen: "always"
  },
  {
    id: "omaplug",
    labelKey: "plugins",
    glyph: "\udb85\udcd9",
    ipcTarget: "omaplug",
    ipcMethod: "toggle",
    hostInTray: true,
    showWhen: "always"
  },
  {
    id: "omarchy.elsewhen",
    labelKey: "worldClock",
    glyph: "\udb80\udde7",
    ipcTarget: "omarchy.elsewhen",
    ipcMethod: "toggle",
    hostInTray: true,
    showWhen: "always"
  },
  {
    id: "orbital.power",
    labelKey: "power",
    glyph: "\udb80\udc79",
    ipcTarget: "omarchy.power",
    ipcMethod: "toggle",
    hostInTray: false,
    showWhen: "onAc"
  },
  {
    id: "orbital.doctor",
    labelKey: "doctor",
    glyph: "\uf21e",
    ipcTarget: "orbital.doctor",
    ipcMethod: "open",
    hostInTray: false,
    showWhen: "healthy"
  }
]

function detectLocale() {
  var lang = ""
  if (typeof Quickshell !== "undefined" && Quickshell.env) {
    lang = Quickshell.env(LOCALE_OVERRIDE_ENV) || ""
  } else if (typeof process !== "undefined" && process.env) {
    lang = process.env[LOCALE_OVERRIDE_ENV] || ""
  }
  return String(lang).toLowerCase().indexOf("pt") === 0 ? "pt" : "en"
}

function normalizeLocale(locale) {
  return String(locale || "").toLowerCase().indexOf("pt") === 0 ? "pt" : "en"
}

function quickAccessSectionTitle(locale) {
  return QUICK_ACCESS_I18N[normalizeLocale(locale)].sectionTitle
}

function quickAccessFocusId(id) {
  return QUICK_ACCESS_FOCUS_PREFIX + String(id || "")
}

function isQuickAccessFocusId(value) {
  return String(value || "").indexOf(QUICK_ACCESS_FOCUS_PREFIX) === 0
}

function cloneQuickAccessSpec(spec) {
  return {
    id: String(spec.id || ""),
    labelKey: spec.labelKey ? String(spec.labelKey) : "",
    label: spec.label !== undefined ? String(spec.label) : undefined,
    description: spec.description !== undefined ? String(spec.description) : undefined,
    glyph: String(spec.glyph || "\uf013"),
    ipcTarget: spec.ipcTarget ? String(spec.ipcTarget) : "",
    ipcMethod: spec.ipcMethod ? String(spec.ipcMethod) : "toggle",
    command: toArray(spec.command),
    hostInTray: spec.hostInTray === true,
    showWhen: spec.showWhen ? String(spec.showWhen) : "always"
  }
}

function normalizeQuickAccessConfig(configuredItems) {
  var byId = {}
  for (var d = 0; d < DEFAULT_QUICK_ACCESS_ITEMS.length; d++) {
    byId[DEFAULT_QUICK_ACCESS_ITEMS[d].id] = DEFAULT_QUICK_ACCESS_ITEMS[d]
  }
  var list = toArray(configuredItems)
  if (!list) {
    return DEFAULT_QUICK_ACCESS_ITEMS.map(cloneQuickAccessSpec)
  }
  var result = []
  for (var i = 0; i < list.length; i++) {
    var raw = list[i]
    if (typeof raw === "string") {
      if (byId[raw]) result.push(cloneQuickAccessSpec(byId[raw]))
      continue
    }
    if (!raw || typeof raw !== "object" || raw.enabled === false) continue
    var id = String(raw.id || "").trim()
    if (!id) continue
    var base = byId[id] || {}
    var merged = {
      id: id,
      labelKey: raw.labelKey !== undefined ? raw.labelKey : base.labelKey,
      label: raw.label !== undefined ? raw.label : base.label,
      description: raw.description !== undefined ? raw.description : base.description,
      glyph: raw.glyph !== undefined ? raw.glyph : base.glyph,
      ipcTarget: raw.ipcTarget !== undefined ? raw.ipcTarget : base.ipcTarget,
      ipcMethod: raw.ipcMethod !== undefined ? raw.ipcMethod : base.ipcMethod,
      command: raw.command !== undefined ? raw.command : base.command,
      hostInTray: raw.hostInTray !== undefined ? raw.hostInTray : base.hostInTray,
      showWhen: raw.showWhen !== undefined ? raw.showWhen : base.showWhen
    }
    result.push(cloneQuickAccessSpec(merged))
  }
  return result
}

function isOnBatteryPower(powerState) {
  if (!powerState || powerState.batteryPresent === false) return false
  if (typeof powerState.onBattery === "boolean") return powerState.onBattery
  var status = String(powerState.batteryStatus || "").trim().toLowerCase()
  if (status === "discharging") return true
  if (status === "charging" || status === "full" || status === "not charging") return false
  if (typeof powerState.powerSupplyOnline === "boolean") return !powerState.powerSupplyOnline
  return false
}

function resolveDoctorStatus(doctorState, isStateValid, lastModifiedEpochMs, nowEpochMs) {
  if (!isStateValid || !doctorState) return "stopped"
  if (doctorState.service && doctorState.service.active === false) return "stopped"

  var now = (nowEpochMs !== undefined && nowEpochMs !== null) ? Number(nowEpochMs) : Date.now()
  var updatedEpoch = 0
  if (doctorState.updated_at) {
    var parsed = Date.parse(doctorState.updated_at)
    if (!isNaN(parsed) && parsed > 0) updatedEpoch = parsed
  }
  if (updatedEpoch === 0 && lastModifiedEpochMs) updatedEpoch = Number(lastModifiedEpochMs)
  if (updatedEpoch === 0 || (now - updatedEpoch) > 60000) return "stale"

  var smartDevices = doctorState.smart ? toArray(doctorState.smart.devices) : null
  if (smartDevices) {
    for (var d = 0; d < smartDevices.length; d++) {
      var dev = smartDevices[d]
      if (dev && (dev.failing === true || String(dev.health).toUpperCase() === "FAILING")) return "critical"
    }
  }
  var failedUnits = toArray(doctorState.failed_units)
  var findings = toArray(doctorState.findings)
  if (failedUnits && failedUnits.length > 0) {
    var hasCritical = false
    var hasFindings = !!(findings && findings.length > 0)
    if (hasFindings) {
      for (var cf = 0; cf < findings.length; cf++) {
        if (findings[cf] && findings[cf].severity === "critical") {
          hasCritical = true
          break
        }
      }
    }
    if (doctorState.status !== "warning" || hasCritical || !hasFindings) return "critical"
  }
  if (doctorState.status === "critical") return "critical"
  if (findings) {
    var sawWarning = false
    for (var f = 0; f < findings.length; f++) {
      var finding = findings[f]
      if (finding && finding.severity === "critical") return "critical"
      if (finding && finding.severity === "warning") sawWarning = true
    }
    if (sawWarning) return "warning"
  }
  if (doctorState.status === "warning") return "warning"
  return "ok"
}

function isDoctorHealthy(status) {
  return String(status || "") === "ok"
}

function shouldShowQuickAccessItem(item, liveState) {
  if (!item) return false
  var rule = String(item.showWhen || "always")
  if (rule === "never") return false
  if (rule === "onAc") {
    return !!(liveState && liveState.batteryPresent && !liveState.onBattery)
  }
  if (rule === "healthy") {
    return !!(liveState && liveState.doctorHealthy === true)
  }
  return true
}

function resolveQuickAccessItems(configuredItems, liveState, locale) {
  var lang = normalizeLocale(locale)
  var dict = QUICK_ACCESS_I18N[lang].items
  var specs = normalizeQuickAccessConfig(configuredItems)
  var out = []
  for (var i = 0; i < specs.length; i++) {
    var spec = specs[i]
    if (!shouldShowQuickAccessItem(spec, liveState)) continue
    var copy = spec.labelKey && dict[spec.labelKey] ? dict[spec.labelKey] : null
    var label = spec.label !== undefined ? spec.label : (copy ? copy.label : spec.id)
    var description = spec.description !== undefined ? spec.description : (copy ? copy.description : label)
    out.push({
      id: spec.id,
      focusId: quickAccessFocusId(spec.id),
      label: label,
      description: description,
      accessibleName: label + ", " + description,
      glyph: spec.glyph,
      ipcTarget: spec.ipcTarget,
      ipcMethod: spec.ipcMethod,
      command: spec.command,
      hostInTray: spec.hostInTray,
      showWhen: spec.showWhen
    })
  }
  return out
}

function hostedQuickAccessSpecs(configuredItems) {
  var specs = normalizeQuickAccessConfig(configuredItems)
  return specs.filter(function(spec) { return spec.hostInTray === true })
}

function drawerSummaryText(trayCount, quickCount, locale) {
  var t = Math.max(0, Math.floor(Number(trayCount) || 0))
  if (t > 0) return summaryText(t)
  var q = Math.max(0, Math.floor(Number(quickCount) || 0))
  if (q === 0) return summaryText(0)
  var strings = QUICK_ACCESS_I18N[normalizeLocale(locale)]
  return q === 1 ? strings.shortcutSingular : strings.shortcutPlural.replace("%d", String(q))
}

function quickAccessCaption(qaItem, trayCount, quickCount, locale) {
  if (qaItem) {
    return {
      name: String(qaItem.label || qaItem.id || ""),
      state: String(qaItem.description || ""),
      idle: false
    }
  }
  if (Math.max(0, Math.floor(Number(trayCount) || 0)) === 0 && Math.max(0, Math.floor(Number(quickCount) || 0)) > 0) {
    return { name: drawerSummaryText(0, quickCount, locale), state: CAPTION_HINT, idle: true }
  }
  return caption(null, trayCount)
}

function sectionedLayout(sectionCounts, options) {
  var counts = asArray(sectionCounts).map(function(n) { return Math.max(0, Math.floor(Number(n) || 0)) })
  var maxCount = 0
  var total = 0
  for (var i = 0; i < counts.length; i++) {
    if (counts[i] > maxCount) maxCount = counts[i]
    total += counts[i]
  }
  var o = options || {}
  var columns = gridLayout(maxCount, { columns: o.columns, cell: o.cell, gap: o.gap, maxRows: 1000 }).columns
  var base = { columns: columns, cell: o.cell, gap: o.gap, maxRows: 1000 }
  var sections = counts.map(function(c) { return gridLayout(c, base) })
  var width = gridLayout(maxCount, base).width
  return { columns: columns, sections: sections, width: width, total: total }
}

function moveFocusSections(index, key, sectionCounts, columns) {
  var counts = asArray(sectionCounts).map(function(n) { return Math.max(0, Math.floor(Number(n) || 0)) })
  var total = 0
  var starts = []
  for (var s = 0; s < counts.length; s++) {
    starts.push(total)
    total += counts[s]
  }
  if (total === 0) return -1
  var cols = Math.max(1, Math.floor(Number(columns) || 1))
  var from = Math.floor(Number(index))
  if (!isFinite(from) || from < 0) return 0
  from = Math.min(from, total - 1)
  var last = total - 1

  var secIdx = 0
  for (var k = 0; k < counts.length; k++) {
    if (from >= starts[k] && from < starts[k] + counts[k]) {
      secIdx = k
      break
    }
  }
  var start = starts[secIdx]
  var size = counts[secIdx]
  var local = from - start
  var row = Math.floor(local / cols)
  var column = local % cols
  var lastRow = Math.floor((size - 1) / cols)

  switch (key) {
  case "left": return Math.max(0, from - 1)
  case "right": return Math.min(last, from + 1)
  case "home": return 0
  case "end": return last
  case "up":
    if (row > 0) return from - cols
    for (var prev = secIdx - 1; prev >= 0; prev--) {
      if (counts[prev] > 0) {
        return starts[prev] + Math.min(Math.floor((counts[prev] - 1) / cols) * cols + column, counts[prev] - 1)
      }
    }
    return from
  case "down":
    if (row < lastRow) return start + Math.min(local + cols, size - 1)
    for (var next = secIdx + 1; next < counts.length; next++) {
      if (counts[next] > 0) {
        return starts[next] + Math.min(column, counts[next] - 1)
      }
    }
    return from
  default: return from
  }
}

// Both grids share one column count (the larger group fills the row width, up to
// the setting), so Active and Idle line up. `options`: columns (max), cell, gap.
function groupedLayout(activeCount, idleCount, options) {
  var a = Math.max(0, Math.floor(Number(activeCount) || 0))
  var i = Math.max(0, Math.floor(Number(idleCount) || 0))
  var o = options || {}
  var columns = gridLayout(Math.max(a, i), { columns: o.columns, cell: o.cell, gap: o.gap, maxRows: 1000 }).columns
  var base = { columns: columns, cell: o.cell, gap: o.gap, maxRows: 1000 }
  var active = gridLayout(a, base)
  var idle = gridLayout(i, base)
  var width = gridLayout(Math.max(a, i), base).width
  return { columns: columns, active: active, idle: idle, width: width, total: a + i }
}

// Keyboard navigation over the two grids in visual order (Active, then Idle). `index` is
// the position in that order; `key` is left/right/up/down/home/end. Left/right walk the
// order, so they carry on from the end of one grid into the next. Up/down keep the column:
// down from the last row of Active lands on the first row of Idle (clamped to its last
// cell), up from the first row of Idle lands on the last row of Active. Down from a short
// last row lands on the final cell. Nothing focused (index < 0): any key focuses the first
// cell. Returns the new index, or -1 when there is nothing to focus.
function moveFocusGrouped(index, key, activeCount, idleCount, columns) {
  var a = Math.max(0, Math.floor(Number(activeCount) || 0))
  var i = Math.max(0, Math.floor(Number(idleCount) || 0))
  var total = a + i
  if (total === 0) return -1
  var cols = Math.max(1, Math.floor(Number(columns) || 1))
  var from = Math.floor(Number(index))
  if (!isFinite(from) || from < 0) return 0
  from = Math.min(from, total - 1)
  var last = total - 1
  var inActive = from < a
  var start = inActive ? 0 : a
  var size = inActive ? a : i
  var local = from - start
  var row = Math.floor(local / cols)
  var column = local % cols
  var lastRow = Math.floor((size - 1) / cols)
  switch (key) {
  case "left": return Math.max(0, from - 1)
  case "right": return Math.min(last, from + 1)
  case "home": return 0
  case "end": return last
  case "up":
    if (row > 0) return from - cols
    if (!inActive && a > 0) return Math.min(Math.floor((a - 1) / cols) * cols + column, a - 1)
    return from
  case "down":
    if (row < lastRow) return start + Math.min(local + cols, size - 1)
    if (inActive && i > 0) return a + Math.min(column, i - 1)
    return from
  default: return from
  }
}

// Tab / Shift+Tab walk the visual order and wrap. Nothing focused: first (or last).
function tabFocus(index, count, backwards) {
  var total = Math.max(0, Math.floor(Number(count) || 0))
  if (total === 0) return -1
  var from = Math.floor(Number(index))
  if (!isFinite(from) || from < 0) return backwards ? total - 1 : 0
  return (Math.min(from, total - 1) + (backwards ? total - 1 : 1)) % total
}

// The focus follows the icon, not its position: a status change while the card
// is open moves an icon between groups.
function indexOfItem(items, id) {
  var key = String(id === undefined || id === null ? "" : id)
  var list = toArray(items)
  if (key === "" || !list) return -1
  for (var n = 0; n < list.length; n++) {
    if (String(list[n] && list[n].id || "") === key) return n
  }
  return -1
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

// Which way the drawer card opens from a bar at `position` (it always opens
// away from the bar), and the Font Awesome chevron that points that way when
// closed and back at the bar when open.
function popupDirection(position) {
  switch (position) {
  case "top": return "down"
  case "left": return "right"
  case "right": return "left"
  default: return "up"
  }
}

function chevronGlyph(position, open) {
  var glyphs = { up: "", down: "", left: "", right: "" }
  var opposite = { up: "down", down: "up", left: "right", right: "left" }
  var direction = popupDirection(position)
  return glyphs[open ? opposite[direction] : direction]
}

// WCAG 2.x contrast. Colours are { r, g, b, a } with 0..1 channels, which is
// what a QML `color` exposes.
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

// The bar is translucent over a wallpaper and the card may be too, so the real
// backdrop is unknown. Judge against both extremes (black and white behind it)
// and keep the worse ratio.
function worstCaseContrast(foreground, background) {
  var black = { r: 0, g: 0, b: 0, a: 1 }
  var white = { r: 1, g: 1, b: 1, a: 1 }
  var onBlack = flatten(background, black)
  var onWhite = flatten(background, white)
  return Math.min(
    contrastRatio(flatten(foreground, onBlack), onBlack),
    contrastRatio(flatten(foreground, onWhite), onWhite))
}

// `preferred` if it already meets `minimum` against `background` (worst case),
// otherwise whichever of black or white does better. Text wants 4.5, focus
// rings and other UI boundaries 3.
function readableColor(preferred, background, minimum) {
  var need = minimum === undefined ? 4.5 : minimum
  if (worstCaseContrast(preferred, background) >= need) return preferred
  var dark = { r: 0, g: 0, b: 0, a: 1 }
  var light = { r: 1, g: 1, b: 1, a: 1 }
  return worstCaseContrast(dark, background) >= worstCaseContrast(light, background) ? dark : light
}

// ---------------------------------------------------------------------------
// Card tokens. A copy of the helpers in orbital.indicators (each Orbital popup
// plugin carries its own so it works without the other and without orbital.ui).
// ---------------------------------------------------------------------------

// Text never renders below `floor` pixels, whatever the theme's scale says.
function textPixels(base, floor) {
  var size = Math.round(Number(base))
  var minimum = Math.round(Number(floor))
  return Math.max(isFinite(size) ? size : 0, isFinite(minimum) ? minimum : 0)
}

// Line height as a multiple of the font size, for sizing a header or a pill.
var LINE_HEIGHT_FACTOR = 1.35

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

function worstOverAll(foreground, backgrounds) {
  var worst = Infinity
  for (var i = 0; i < backgrounds.length; i++) worst = Math.min(worst, worstCaseContrast(foreground, backgrounds[i]))
  return worst
}

var CONTRAST_STEP = 0.04
var CONTRAST_STEPS = 25

// `fg` mixed toward `toward` (normally the theme's text colour) in 4% steps
// until it meets `minimum` on every background, so a red stays reddish instead
// of collapsing to black or white. `fg` itself if it already passes.
function ensureContrast(fg, backgrounds, minimum, toward) {
  var need = minimum === undefined ? 4.5 : minimum
  var surfaces = toArray(backgrounds) || [backgrounds]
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

// Alphas of the surfaces a cell or a button can have (text colour over the card).
var RAISED_ALPHA = 0.05
var HOVER_ALPHA = 0.10
var PRESSED_ALPHA = 0.16
var OUTLINE_ALPHA = 0.18
var HIGHLIGHT_ALPHA = 0.08
var ACCENT_TINT_ALPHA = 0.16
var URGENT_ROW_ALPHA = 0.12
var SECONDARY_ALPHA_FLOOR = 0.72
var SECONDARY_ALPHA_STEP = 0.04

// Every surface text can land on: the card, a raised one, a hovered one, a pressed one.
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

// What the card derives from the theme's colours:
//   secondaryAlpha  alpha of the secondary text (AA everywhere);
//   urgentText      the risk colour as readable text (tone kept);
//   urgentGlyph     the risk colour as badge/glyph (3:1), the theme's own if it passes;
//   accent          the accent as focus ring (3:1).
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
    isArrayLike: isArrayLike,
    toArray: toArray,
    asArray: asArray,
    clonePlainValue: clonePlainValue,
    itemNamed: itemNamed,
    entryId: entryId,
    layoutHasWidget: layoutHasWidget,
    ownedByOmarchy: ownedByOmarchy,
    displayName: displayName,
    classify: classify,
    sortDrawerItems: sortDrawerItems,
    sortPinnedItems: sortPinnedItems,
    sanitizeColumns: sanitizeColumns,
    gridLayout: gridLayout,
    groupedLayout: groupedLayout,
    iconSize: iconSize,
    popupGap: popupGap,
    STATUS_PASSIVE: STATUS_PASSIVE,
    STATUS_ACTIVE: STATUS_ACTIVE,
    STATUS_NEEDS_ATTENTION: STATUS_NEEDS_ATTENTION,
    isIdle: isIdle,
    needsAttention: needsAttention,
    groupItems: groupItems,
    plainText: plainText,
    statusLabel: statusLabel,
    accessibleName: accessibleName,
    summaryText: summaryText,
    CAPTION_HINT: CAPTION_HINT,
    caption: caption,
    LOCALE_OVERRIDE_ENV: LOCALE_OVERRIDE_ENV,
    QUICK_ACCESS_FOCUS_PREFIX: QUICK_ACCESS_FOCUS_PREFIX,
    DEFAULT_QUICK_ACCESS_ITEMS: DEFAULT_QUICK_ACCESS_ITEMS,
    detectLocale: detectLocale,
    normalizeLocale: normalizeLocale,
    quickAccessSectionTitle: quickAccessSectionTitle,
    quickAccessFocusId: quickAccessFocusId,
    isQuickAccessFocusId: isQuickAccessFocusId,
    normalizeQuickAccessConfig: normalizeQuickAccessConfig,
    isOnBatteryPower: isOnBatteryPower,
    resolveDoctorStatus: resolveDoctorStatus,
    isDoctorHealthy: isDoctorHealthy,
    shouldShowQuickAccessItem: shouldShowQuickAccessItem,
    resolveQuickAccessItems: resolveQuickAccessItems,
    hostedQuickAccessSpecs: hostedQuickAccessSpecs,
    drawerSummaryText: drawerSummaryText,
    quickAccessCaption: quickAccessCaption,
    sectionedLayout: sectionedLayout,
    moveFocusSections: moveFocusSections,
    moveFocusGrouped: moveFocusGrouped,
    tabFocus: tabFocus,
    indexOfItem: indexOfItem,
    scrollOffsetForRect: scrollOffsetForRect,
    popupDirection: popupDirection,
    chevronGlyph: chevronGlyph,
    textPixels: textPixels,
    LINE_HEIGHT_FACTOR: LINE_HEIGHT_FACTOR,
    contrastRatio: contrastRatio,
    worstCaseContrast: worstCaseContrast,
    readableColor: readableColor,
    composeOver: composeOver,
    ensureContrast: ensureContrast,
    secondaryAlpha: secondaryAlpha,
    popupSurfaces: popupSurfaces,
    derivePalette: derivePalette,
    RAISED_ALPHA: RAISED_ALPHA,
    HOVER_ALPHA: HOVER_ALPHA,
    PRESSED_ALPHA: PRESSED_ALPHA,
    OUTLINE_ALPHA: OUTLINE_ALPHA,
    HIGHLIGHT_ALPHA: HIGHLIGHT_ALPHA,
    ACCENT_TINT_ALPHA: ACCENT_TINT_ALPHA,
    URGENT_ROW_ALPHA: URGENT_ROW_ALPHA
  }
}
