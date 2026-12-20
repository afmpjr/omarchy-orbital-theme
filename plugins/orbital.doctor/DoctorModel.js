// DoctorModel.js — Pure data model and parsing logic for omarchy-doctor.
// Kept Qt-free so it can be thoroughly unit tested under Node.js.
// Complies with the Orbital theme design tokens and failure resilience rules.

var _i18n = null;
if (typeof require !== "undefined") {
  try {
    _i18n = require("./I18n.js");
  } catch (e) {}
}

function setI18n(instance) {
  _i18n = instance;
}

function getI18n() {
  return _i18n;
}

// Plural-aware translation: picks the singular/plural key by count (see I18n.tn).
function trn(n, singularKey, pluralKey, params, locale) {
  if (_i18n && typeof _i18n.tn === "function") {
    return _i18n.tn(n, singularKey, pluralKey, params, locale);
  }
  return tr(Number(n) === 1 ? singularKey : pluralKey, params, locale);
}

function tr(key, params, locale) {
  if (_i18n && typeof _i18n.t === "function") {
    return _i18n.t(key, params, locale);
  }
  if (params !== undefined && params !== null) {
    var args = Array.isArray(params) ? params : [params];
    var idx = 0;
    return String(key).replace(/%[sd]/g, function() {
      return idx < args.length ? String(args[idx++]) : "";
    });
  }
  return key;
}

/**
 * Parses raw JSON text safely with exception containment.
 * Never throws or crashes the host QML engine on truncated or missing files.
 * @param {string} rawText - Raw content of state.json
 * @returns {{ valid: boolean, state: object|null, error?: string }}
 */
function parseState(rawText) {
  if (rawText === null || rawText === undefined) {
    return { valid: false, state: null, error: "Null or undefined input" };
  }
  var text = String(rawText).trim();
  if (text.length === 0) {
    return { valid: false, state: null, error: "Empty input" };
  }
  try {
    var parsed = JSON.parse(text);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return { valid: false, state: null, error: "State must be an object" };
    }
    // Guarantee minimal safe properties
    if (!parsed.metrics || typeof parsed.metrics !== "object") {
      parsed.metrics = {};
    }
    if (!Array.isArray(parsed.failed_units)) {
      parsed.failed_units = [];
    }
    if (!Array.isArray(parsed.findings)) {
      parsed.findings = [];
    }
    if (parsed.failed_units.length === 0 && parsed.findings.length > 0) {
      for (var fi = 0; fi < parsed.findings.length; fi++) {
        var fObj = parsed.findings[fi];
        if (fObj && (fObj.id === "failed_services" || fObj.id === "failed_units") && typeof fObj.title === "string") {
          var colonIdx = fObj.title.indexOf(":");
          if (colonIdx !== -1) {
            var rawUnits = fObj.title.slice(colonIdx + 1).split(",");
            for (var ui = 0; ui < rawUnits.length; ui++) {
              var cleaned = rawUnits[ui].replace(/\s*\([^)]*\)\s*/g, "").trim();
              if (cleaned.length > 0) {
                parsed.failed_units.push({ name: cleaned });
              }
            }
          }
        }
      }
    }
    if (!Array.isArray(parsed.recent_actions)) {
      parsed.recent_actions = [];
    }
    return { valid: true, state: parsed };
  } catch (err) {
    return { valid: false, state: null, error: err.message };
  }
}

/**
 * Limits come from the daemon (state.json `thresholds`), so the panel and the
 * monitor can never disagree. The fallbacks mirror the daemon defaults and only
 * apply to a state file written by an older daemon. The daemon publishes no
 * PSI warning limit, so it is derived as PSI_WARN_RATIO x the critical limit.
 * @param {object|null} doctorState
 * @returns {{diskWarn:number, diskCritical:number, memWarn:number, memCrit:number,
 *   cpuPsi:number, memPsi:number, ioPsi:number,
 *   cpuPsiWarn:number, memPsiWarn:number, ioPsiWarn:number}}
 */
var PSI_WARN_RATIO = 0.3;

function criticalLimits(doctorState) {
  var published = (doctorState && doctorState.thresholds) || {};
  function pick(key, fallback) {
    return typeof published[key] === "number" ? published[key] : fallback;
  }
  var cpu = pick("cpu_pressure_critical_average10_percent", 50.0);
  var mem = pick("memory_pressure_critical_average10_percent", 50.0);
  var io = pick("io_pressure_critical_average10_percent", 50.0);
  return {
    diskWarn: pick("disk_warning_percent", 75.0),
    diskCritical: pick("disk_critical_percent", 90.0),
    memWarn: pick("memory_warning_percent", 85.0),
    memCrit: pick("memory_critical_percent", 93.0),
    cpuPsi: cpu,
    memPsi: mem,
    ioPsi: io,
    cpuPsiWarn: cpu * PSI_WARN_RATIO,
    memPsiWarn: mem * PSI_WARN_RATIO,
    ioPsiWarn: io * PSI_WARN_RATIO
  };
}

/**
 * Tier of a percentage against its warning and critical limits.
 * @returns {"ok"|"warning"|"critical"}
 */
function barTier(percent, warn, crit) {
  if (percent === null || percent === undefined || isNaN(percent)) return "ok";
  var v = Number(percent);
  if (typeof crit === "number" && v >= crit) return "critical";
  if (typeof warn === "number" && v >= warn) return "warning";
  return "ok";
}

/**
 * Resolves whether the Doctor bar indicator should be visible on the bar.
 * When showOnlyOnAnomaly is enabled (the default), healthy ("ok") state stays
 * hidden from the bar and only warning/critical/stale/stopped states appear.
 * When hasInitialRead is explicitly false, stays hidden until the initial
 * state file read completes so healthy startups do not flash an indicator.
 *
 * @param {string} status - Output of resolveStatus()
 * @param {boolean} [showOnlyOnAnomaly=true] - Hide when healthy
 * @param {boolean} [hasInitialRead=true] - Whether state.json has been read once
 * @returns {boolean}
 */
function shouldShowBarWidget(status, showOnlyOnAnomaly, hasInitialRead) {
  if (showOnlyOnAnomaly === false) return true;
  if (hasInitialRead === false) return false;
  return String(status || "") !== "ok";
}

/**
 * Resolves the overarching health status of the system.
 * Possible returns: "ok" | "warning" | "critical" | "stale" | "stopped"
 *
 * @param {object|null} doctorState - The parsed state object
 * @param {boolean} isStateValid - Whether the file parsed cleanly
 * @param {number} [lastModifiedEpochMs] - Optional mtime fallback
 * @param {number} [nowEpochMs] - Current timestamp for deterministic testing
 * @returns {string} Macro status
 */
function resolveStatus(doctorState, isStateValid, lastModifiedEpochMs, nowEpochMs) {
  if (!isStateValid || !doctorState) {
    return "stopped";
  }

  // Service daemon active state
  if (doctorState.service && doctorState.service.active === false) {
    return "stopped";
  }

  // Stale detection: more than 60 seconds (2 cycles) without an update
  var now = (nowEpochMs !== undefined && nowEpochMs !== null) ? Number(nowEpochMs) : Date.now();
  var updatedEpoch = 0;
  if (doctorState.updated_at) {
    var parsed = Date.parse(doctorState.updated_at);
    if (!isNaN(parsed) && parsed > 0) {
      updatedEpoch = parsed;
    }
  }
  if (updatedEpoch === 0 && lastModifiedEpochMs) {
    updatedEpoch = Number(lastModifiedEpochMs);
  }

  if (updatedEpoch === 0 || (now - updatedEpoch) > 60000) {
    return "stale";
  }

  // Hardware SMART failure check
  if (doctorState.smart && Array.isArray(doctorState.smart.devices)) {
    for (var d = 0; d < doctorState.smart.devices.length; d++) {
      var dev = doctorState.smart.devices[d];
      if (dev && (dev.failing === true || String(dev.health).toUpperCase() === "FAILING")) {
        return "critical";
      }
    }
  }

  // Systemd failed units check
  // A "warning" verdict from the daemon must not be escalated to "critical"
  // when every finding is merely warning/info. However, when findings are
  // absent (e.g. tests populating failed_units directly) or an explicit
  // critical finding exists, failed units remain critical.
  if (Array.isArray(doctorState.failed_units) && doctorState.failed_units.length > 0) {
    var hasCriticalFinding = false;
    var hasFindings = Array.isArray(doctorState.findings) && doctorState.findings.length > 0;
    if (hasFindings) {
      for (var cf = 0; cf < doctorState.findings.length; cf++) {
        var cfFinding = doctorState.findings[cf];
        if (cfFinding && cfFinding.severity === "critical") {
          hasCriticalFinding = true;
          break;
        }
      }
    }
    if (doctorState.status !== "warning" || hasCriticalFinding || !hasFindings) {
      return "critical";
    }
  }

  // Explicit critical verdict
  if (doctorState.status === "critical") {
    return "critical";
  }

  // Findings severity check (daemon-published, already sustained-window based)
  if (Array.isArray(doctorState.findings)) {
    var sawWarning = false;
    for (var f = 0; f < doctorState.findings.length; f++) {
      var finding = doctorState.findings[f];
      if (finding && finding.severity === "critical") return "critical";
      if (finding && finding.severity === "warning") sawWarning = true;
    }
    if (sawWarning) return "warning";
  }

  // The daemon verdict is the authority for the badge: instantaneous PSI or
  // disk readings must never override it (transient spikes are not incidents).
  if (doctorState.status === "warning") {
    return "warning";
  }
  if (doctorState.status === "ok") {
    return "ok";
  }

  // Fallback ONLY for state files without a `status` field: derive from raw metrics.
  var limits = criticalLimits(doctorState);
  var disk = doctorState.metrics && doctorState.metrics.disk;
  var diskPcts = [];
  if (disk) {
    if (typeof disk.percent_used === "number") diskPcts.push(disk.percent_used);
    if (Array.isArray(disk.partitions)) {
      for (var p = 0; p < disk.partitions.length; p++) {
        if (disk.partitions[p] && typeof disk.partitions[p].percent_used === "number") {
          diskPcts.push(disk.partitions[p].percent_used);
        }
      }
    }
  }
  var psi = doctorState.metrics && doctorState.metrics.psi;
  function psiAvg10(r) {
    return r && ((r.some && r.some.avg10) || r.some_avg10);
  }
  var psiVals = psi ? [psiAvg10(psi.cpu), psiAvg10(psi.memory), psiAvg10(psi.io)] : [];
  var psiCrit = [limits.cpuPsi, limits.memPsi, limits.ioPsi];
  var isWarning = false;
  for (var d2 = 0; d2 < diskPcts.length; d2++) {
    if (diskPcts[d2] >= limits.diskCritical) return "critical";
    if (diskPcts[d2] >= 80.0) isWarning = true;
  }
  for (var q = 0; q < psiVals.length; q++) {
    if (typeof psiVals[q] !== "number") continue;
    if (psiVals[q] >= psiCrit[q]) return "critical";
    if (psiVals[q] >= 15.0) isWarning = true;
  }
  if (isWarning) return "warning";

  if (doctorState.status === "ok") {
    return "ok";
  }

  return "ok";
}

/**
 * Resolves whether the Doctor bar indicator should be visible on the bar.
 * When showOnlyOnAnomaly is enabled (the default), healthy ("ok") state stays
 * hidden from the bar and only warning/critical/stale/stopped states appear.
 * When hasInitialRead is explicitly false, stays hidden until the initial
 * state file read completes so healthy startups do not flash an indicator.
 *
 * @param {string} status - Output of resolveStatus()
 * @param {boolean} [showOnlyOnAnomaly=true] - Hide when healthy
 * @param {boolean} [hasInitialRead=true] - Whether state.json has been read once
 * @returns {boolean}
 */
function shouldShowBarWidget(status, showOnlyOnAnomaly, hasInitialRead) {
  if (showOnlyOnAnomaly === false) return true;
  if (hasInitialRead === false) return false;
  return String(status || "") !== "ok";
}

/**
 * Formats a byte quantity into a human-readable string.
 * @param {number|null|undefined} bytes - Number of bytes
 * @returns {string} Formatted string (e.g. "1.8 GiB", "142.0 GB", "0 B")
 */
function formatBytes(bytes) {
  if (bytes === null || bytes === undefined || isNaN(bytes)) {
    return "N/D";
  }
  var n = Number(bytes);
  if (n <= 0) return "0 B";
  var k = 1024;
  var units = ["B", "KiB", "MiB", "GiB", "TiB", "PiB"];
  var i = Math.floor(Math.log(n) / Math.log(k));
  if (i >= units.length) i = units.length - 1;
  var formatted = (n / Math.pow(k, i)).toFixed(1);
  // Strip trailing .0 if integer
  if (formatted.slice(-2) === ".0") {
    formatted = formatted.slice(0, -2);
  }
  return formatted + " " + units[i];
}

/**
 * Formats a percentage value.
 * @param {number|null|undefined} value - Numeric percentage
 * @returns {string} Formatted percentage or "N/D"
 */
function formatPercent(value) {
  if (value === null || value === undefined || isNaN(value)) {
    return "N/D";
  }
  var v = Number(value);
  var rounded = Math.round(v * 10) / 10;
  return rounded + "%";
}

/**
 * Returns a human-friendly relative time string localized to the current locale.
 * Default canonical language: English ("now", "14s ago", "2m ago", "1h ago", "2d ago").
 * Localized Portuguese when in pt ("agora", "há 14s", "há 2m", "há 1h", "há 2d").
 * @param {string|number} isoOrTimestamp - ISO 8601 string or epoch milliseconds
 * @param {number} [nowEpochMs] - Current timestamp
 * @param {string} [locale] - Optional locale override ("en" or "pt")
 * @returns {string} Relative time string
 */
function relativeTime(isoOrTimestamp, nowEpochMs, locale) {
  if (!isoOrTimestamp) return "N/D";
  var epoch = typeof isoOrTimestamp === "number" ? isoOrTimestamp : Date.parse(isoOrTimestamp);
  if (isNaN(epoch) || epoch <= 0) return "N/D";

  var now = (nowEpochMs !== undefined && nowEpochMs !== null) ? Number(nowEpochMs) : Date.now();
  var deltaSec = Math.max(0, Math.floor((now - epoch) / 1000));

  if (deltaSec < 5) return tr("now", null, locale);
  if (deltaSec < 60) return tr("%ss ago", [deltaSec], locale);
  var deltaMin = Math.floor(deltaSec / 60);
  if (deltaMin < 60) return tr("%sm ago", [deltaMin], locale);
  var deltaHours = Math.floor(deltaMin / 60);
  if (deltaHours < 24) return tr("%sh ago", [deltaHours], locale);
  var deltaDays = Math.floor(deltaHours / 24);
  return tr("%sd ago", [deltaDays], locale);
}

/**
 * Generates descriptive tooltip text for the bar button hover state.
 * @param {object|null} doctorState - State object
 * @param {string} status - Resolved status
 * @param {string} [locale] - Optional locale override
 * @returns {string} Tooltip string
 */
function compactSummary(text) {
  if (!text) return "";
  var s = String(text).replace(/^Why it is slow:\s*/i, "").trim();
  var dotIdx = s.indexOf(". Failed units:");
  if (dotIdx !== -1) {
    s = s.slice(0, dotIdx);
  }
  if (s.length > 64) {
    return s.slice(0, 61) + "...";
  }
  return s;
}

function tooltipFor(doctorState, status, locale) {
  if (status === "stopped") {
    return tr("omarchy-doctor: Inactive Monitor", null, locale);
  }
  if (status === "stale") {
    return tr("omarchy-doctor: Data Stale", null, locale);
  }
  if (status === "critical") {
    var critDetail = "";
    if (doctorState) {
      if (Array.isArray(doctorState.failed_units) && doctorState.failed_units.length > 0) {
        critDetail = trn(doctorState.failed_units.length, "%d failed service", "%d failed services", [doctorState.failed_units.length], locale);
      } else if (doctorState.metrics && doctorState.metrics.disk && doctorState.metrics.disk.percent_used >= criticalLimits(doctorState).diskCritical) {
        critDetail = tr("Disk at %s", [Math.round(doctorState.metrics.disk.percent_used) + "%"], locale);
      } else if (doctorState.summary) {
        critDetail = compactSummary(doctorState.summary);
      }
    }
    return tr("omarchy-doctor: CRITICAL (%s)", [critDetail || tr("Critical condition", null, locale)], locale);
  }
  if (status === "warning") {
    var warnDetail = "";
    if (doctorState) {
      if (doctorState.metrics && doctorState.metrics.disk && doctorState.metrics.disk.percent_used >= 80) {
        warnDetail = tr("Disk at %s", [Math.round(doctorState.metrics.disk.percent_used) + "%"], locale);
      } else if (doctorState.summary) {
        warnDetail = compactSummary(doctorState.summary);
      }
    }
    return tr("omarchy-doctor: Attention (%s)", [warnDetail || tr("Attention needed", null, locale)], locale);
  }
  return tr("omarchy-doctor: Healthy System", null, locale);
}

// Interim fallbacks (decision D1): orbital.ui does not publish warning/success yet.
// Used only when `tokens.warning` / `tokens.success` are absent.
var FALLBACK_WARNING = "#D9B66A";
var FALLBACK_SUCCESS = "#7BC29A";

/**
 * Shared palette of the doctor plugin (panel and bar widget), built from the
 * Orbital tokens. warning/success read the tokens when they exist.
 * @param {object} tokens - OrbitalTokens instance
 * @returns {{text:*, textSecondary:*, accent:*, warning:*, success:*, dangerBase:*, dangerText:*}}
 */
function palette(tokens) {
  var t = tokens || {};
  var secondary = (typeof t.alpha === "function" && t.text !== undefined) ? t.alpha(t.text, 0.72) : undefined;
  return {
    text: t.text,
    textSecondary: secondary,
    accent: t.accent,
    warning: t.warning !== undefined ? t.warning : FALLBACK_WARNING,
    success: t.success !== undefined ? t.success : FALLBACK_SUCCESS,
    dangerBase: t.dangerBase,
    dangerText: t.dangerText
  };
}

/**
 * Resolves color for status dot according to Orbital tokens.
 * `warning` / `success` / `dangerBase` / `textSecondary` come from the panel's
 * token object; the literals only apply when a caller passes no tokens.
 * @param {string} status - Macro status
 * @param {object} [tokens] - Theme tokens
 * @returns {string} Color hex or rgba
 */
function colorForStatus(status, tokens) {
  var t = tokens || {};
  if (status === "critical") {
    return t.dangerBase || "#E86A6A";
  }
  if (status === "warning") {
    return t.warning || FALLBACK_WARNING;
  }
  if (status === "stale" || status === "stopped") {
    return t.textSecondary || t.muted || "#91A4BB";
  }
  return t.success || FALLBACK_SUCCESS;
}

/**
 * Colour of a bar/value for a tier: neutral below warning.
 * @param {string} tier - "ok" | "warning" | "critical"
 * @param {object} [tokens]
 * @param {boolean} [forText] - use the text-safe critical colour
 */
function tierColor(tier, tokens, forText) {
  var t = tokens || {};
  if (tier === "critical") {
    return (forText ? (t.dangerText || t.dangerBase) : t.dangerBase) || "#E86A6A";
  }
  if (tier === "warning") return t.warning || FALLBACK_WARNING;
  return t.textSecondary || "#91A4BB";
}

/**
 * Returns the colour of a PSI pressure gauge.
 * @param {number|null|undefined} valuePercent - PSI avg10 value
 * @param {object} [tokens] - Theme tokens
 * @param {number} [criticalPercent] - Daemon-published critical limit
 * @param {number} [warningPercent] - Derived warning limit (criticalLimits)
 * @returns {string} Color hex
 */
function psiColor(valuePercent, tokens, criticalPercent, warningPercent) {
  var crit = typeof criticalPercent === "number" ? criticalPercent : 50.0;
  var warn = typeof warningPercent === "number" ? warningPercent : crit * PSI_WARN_RATIO;
  return tierColor(barTier(valuePercent, warn, crit), tokens, false);
}

/**
 * Returns color for disk space progress bars.
 * @param {number|null|undefined} percent - Percent used
 * @param {object} [tokens] - Theme tokens
 * @param {number} [criticalPercent] - Daemon-published critical limit
 * @param {number} [warningPercent] - Daemon-published warning limit
 * @returns {string} Color hex
 */
function diskColor(percent, tokens, criticalPercent, warningPercent) {
  var crit = typeof criticalPercent === "number" ? criticalPercent : 90.0;
  var warn = typeof warningPercent === "number" ? warningPercent : 75.0;
  return tierColor(barTier(percent, warn, crit), tokens, false);
}

/**
 * Generates summary description for systemd units.
 * @param {Array|null} failedUnits - List of failed units
 * @param {string} [locale] - Optional locale override
 * @returns {{ ok: boolean, text: string, count: number }}
 */
function systemdStatusSummary(failedUnits, locale) {
  var list = Array.isArray(failedUnits) ? failedUnits : [];
  if (list.length === 0) {
    return {
      ok: true,
      text: tr("System services: all running", null, locale),
      count: 0
    };
  }
  var unknownName = tr("unknown service", null, locale);
  var names = list.map(function(u) {
    return (u && (u.name || u.unit)) ? (u.name || u.unit) : unknownName;
  }).join(", ");
  return {
    ok: false,
    text: trn(list.length, "%d service failed: %s", "%d services failed: %s", [list.length, names], locale),
    count: list.length
  };
}

/**
 * Tallest card that still leaves `inset` between the card and the screen edge
 * opposite the bar. The card hangs `inset` from the bar edge as well, so the same
 * margin applies above and below: usable height = screen - bar - 2 * inset. `inset`
 * is the single edge token of the panel (also used for the side margins). Returns 0
 * (no cap) while the screen size is unknown.
 * @param {number} screenH
 * @param {number} barThickness
 * @param {number} inset
 * @returns {number}
 */
function cardMaxHeight(screenH, barThickness, inset) {
  var h = Number(screenH);
  if (!isFinite(h) || h <= 0) return 0;
  var bar = Math.max(0, Number(barThickness) || 0);
  var m = Math.max(0, Number(inset) || 0);
  return Math.max(120, h - bar - m * 2);
}

function formatSmartTemperature(dev) {
  var raw = dev.temperature !== undefined && dev.temperature !== null && dev.temperature !== ""
    ? dev.temperature
    : dev.temperature_celsius;
  if (raw === undefined || raw === null || raw === "") {
    return "";
  }
  var text = String(raw).trim();
  if (text.indexOf("°") !== -1) {
    return text;
  }
  return text + "°C";
}

function formatSmartAlerts(alerts) {
  if (!Array.isArray(alerts) || alerts.length === 0) {
    return "";
  }
  var items = [];
  for (var i = 0; i < alerts.length; i++) {
    var alert = alerts[i];
    if (!alert || !alert.attribute) continue;
    var item = alert.attribute + "=" + alert.raw_value;
    if (typeof alert.delta === "number" && alert.delta > 0) {
      item += " (+" + alert.delta + ")";
    }
    items.push(item);
  }
  return items.join(", ");
}

/**
 * Generates summary description for SMART storage health.
 * @param {object|null} smart - SMART metadata
 * @param {string} [locale] - Optional locale override
 * @returns {{ available: boolean, ok: boolean, critical?: boolean, warning?: boolean, text: string, devices?: Array }}
 */
function smartStatusSummary(smart, locale) {
  if (!smart || smart.available !== true) {
    return {
      available: false,
      ok: true,
      critical: false,
      warning: false,
      devices: [],
      text: tr("Disk health: needs permission (pending)", null, locale)
    };
  }
  var devices = Array.isArray(smart.devices) ? smart.devices : [];
  if (devices.length === 0) {
    return {
      available: true,
      ok: true,
      critical: false,
      warning: false,
      devices: [],
      text: tr("Disk health: no disks found", null, locale)
    };
  }
  var failingDevices = [];
  var warningDevices = [];
  var deviceRows = [];
  var parts = [];
  var defaultDiskName = tr("disk", null, locale);
  for (var i = 0; i < devices.length; i++) {
    var dev = devices[i];
    if (!dev) continue;
    var name = dev.device || (dev.path ? dev.path.replace("/dev/", "") : defaultDiskName);
    var health = dev.health || (dev.failing ? "FAILING" : "OK");
    var temp = formatSmartTemperature(dev);
    var isFailing = dev.failing === true || String(health).toUpperCase() === "FAILING";
    var alerts = Array.isArray(dev.alerts) ? dev.alerts : [];
    var alertText = formatSmartAlerts(alerts);
    var hasWarning = dev.warning === true || alerts.length > 0;
    if (isFailing) {
      failingDevices.push(name);
    } else if (hasWarning) {
      warningDevices.push(name);
    }
    var baseLabel = "/dev/" + name + " (" + health + (temp ? ", " + temp : "") + ")";
    var rowLine = baseLabel + (alertText ? " • " + alertText : "");
    parts.push(rowLine);
    deviceRows.push({
      device: name,
      path: "/dev/" + name,
      health: health,
      temperature: temp,
      failing: isFailing,
      warning: hasWarning,
      cached: dev.cached === true,
      ok: !isFailing && !hasWarning,
      alerts: alerts,
      alertText: alertText,
      line: rowLine
    });
  }
  if (failingDevices.length > 0) {
    return {
      available: true,
      ok: false,
      critical: true,
      warning: false,
      devices: deviceRows,
      text: tr("WARNING: disk %s may be about to fail!", [failingDevices.join(", ")], locale)
    };
  }
  if (warningDevices.length > 0) {
    return {
      available: true,
      ok: false,
      critical: false,
      warning: true,
      devices: deviceRows,
      text: tr("Disk warning: %s", [parts.join(" • ")], locale)
    };
  }
  return {
    available: true,
    ok: true,
    critical: false,
    warning: false,
    devices: deviceRows,
    text: tr("Disks: %s", [parts.join(" • ")], locale)
  };
}

// Icons the plugin ships under icons/ (white strokes). The system symbolic set has a
// dark grey fill (#2e3436) that OrbitalIcon's colourisation keeps dark, so these
// names are resolved from the plugin directory instead.
var LOCAL_ICONS = [
  "dialog-error-symbolic", "dialog-warning-symbolic", "dialog-information-symbolic",
  "emblem-default-symbolic", "system-run-symbolic", "system-search-symbolic",
  "text-x-generic-symbolic", "drive-harddisk-symbolic", "process-working-symbolic",
  "edit-clear-all-symbolic", "view-reveal-symbolic",
  "usage-symbolic", "chevron-left-symbolic", "chevron-right-symbolic", "arrow-up-symbolic",
  "arrow-down-symbolic", "sort-symbolic", "pause-symbolic", "play-symbolic", "refresh-symbolic",
  "terminal-symbolic"
];

/**
 * Maps an automatic action type to an appropriate symbolic SVG icon.
 * @param {string} actionType - The type of action performed
 * @returns {string} Freedesktop symbolic icon name
 */
function recentActionIcon(actionType) {
  var t = String(actionType || "").toLowerCase();
  if (t === "pacman_cache" || t === "packages") {
    return "application-x-executable-symbolic";
  }
  if (t === "docker_cache" || t === "docker_volumes" || t === "docker_images") {
    return "emblem-system-symbolic";
  }
  if (t === "systemd_journal" || t === "journal" || t === "old_logs") {
    return "preferences-desktop-appearance-symbolic";
  }
  return "emblem-system-symbolic";
}

/**
 * Resolves metadata for the header status pill tag.
 * @param {string} status - Macro status
 * @param {string} [locale] - Optional locale override
 * @returns {{ text: string, status: string }}
 */
function badgeInfo(status, locale) {
  if (status === "ok") {
    return { text: tr("SYSTEM HEALTHY", null, locale), status: "ok" };
  }
  if (status === "warning") {
    return { text: tr("ATTENTION NEEDED", null, locale), status: "warning" };
  }
  if (status === "critical") {
    return { text: tr("CRITICAL CONDITION", null, locale), status: "critical" };
  }
  if (status === "stale") {
    return { text: tr("DATA STALE", null, locale), status: "stale" };
  }
  return { text: tr("MONITOR DISCONNECTED", null, locale), status: "stopped" };
}

// Findings shown as housekeeping (display only): the daemon may rate them
// "warning", but they are reclaimable space with a safe action. Header status,
// section dots and summaries keep using the raw daemon severity.
var MAINTENANCE_IDS = ["docker", "coredumps"];
var MAINTENANCE_PREFIXES = ["cleanup_opportunity:"];

/**
 * Display tier of a finding: "maintenance" | "warning" | "critical".
 * @param {object} finding
 * @param {string} severity - lower-cased daemon severity
 */
function findingTier(finding, severity) {
  var id = String((finding && finding.id) || "");
  if (severity === "critical") return "critical";
  if (MAINTENANCE_IDS.indexOf(id) !== -1) return "maintenance";
  for (var i = 0; i < MAINTENANCE_PREFIXES.length; i++) {
    if (id.indexOf(MAINTENANCE_PREFIXES[i]) === 0) return "maintenance";
  }
  if (severity === "info") return "maintenance";
  return "warning";
}

// --- Plain-language finding texts ---------------------------------------------
// The daemon words findings in technical terms. The panel shows these everyday
// titles/tips instead, keyed by finding id (exact id, or prefix ending in ":").
// Unknown ids fall back to the daemon's own title and suggestion. Keys are English
// I18n keys; "%s" is filled with the first percentage found in the daemon title.
var PLAIN_FINDINGS = {
  memory_usage: { title: "Memory is almost full", tip: "Close programs you are not using, such as extra browser tabs." },
  swap_usage: { title: "Overflow memory on disk is %s full", tip: "Close programs you are not using, such as extra browser tabs." },
  swap_activity: { title: "Your computer is running low on memory", tip: "Close programs you are not using, such as extra browser tabs." },
  memory_pressure: { title: "Programs are waiting for memory", tip: "Close programs you are not using, such as extra browser tabs." },
  cpu_pressure: { title: "Programs are waiting for the processor", tip: "Wait for running tasks to finish or close heavy programs." },
  io_pressure: { title: "Programs are waiting for the disk", tip: "Wait for large copies or downloads to finish, or close heavy programs." },
  load: { title: "Your computer is working very hard", tip: "Wait for running tasks to finish or close heavy programs." },
  stale_processes: { title: "Old programs are still running in the background", tip: "Close programs you are not using." },
  blocked_processes: { title: "Programs are stuck waiting for disk space", tip: "Free up disk space with Full cleanup." },
  docker: { title: "Docker has space you can free", tip: "Clean Docker to free disk space." },
  "cleanup_opportunity:": { title: "Space can be freed", tip: "Use Full cleanup to free this space safely." },
  measurement_gap: { title: "Some cleanup spots could not be checked", tip: "Open the report to see which ones." },
  coredumps: { title: "Some programs crashed recently", tip: "Old program crash reports take up space. Dismiss them once you have looked at them." },
  "disk_usage:": { title: "The disk is almost full", tip: "Delete files you no longer need, or use Full cleanup." },
  "btrfs_space:": { title: "The disk is running out of space", tip: "Free up space with Full cleanup." },
  "storage_hardware:": { title: "The disk is slower than expected", tip: "Open the report for details." },
  failed_services: { title: "Some system services failed", tip: "See which services failed and why. You can clear the failure from there." },
  failed_units: { title: "Some system services failed", tip: "See which services failed and why. You can clear the failure from there." }
};
// smart_health depends on severity
var PLAIN_SMART = {
  critical: { title: "A disk may be about to fail", tip: "Back up your files now." },
  warning: { title: "A disk is showing warning signs", tip: "Back up your files and open the report for details." },
  info: { title: "Disk health could not be checked", tip: "Open the report for details." }
};

function _plainEntry(id, severity) {
  if (id === "smart_health") return PLAIN_SMART[severity] || PLAIN_SMART.info;
  if (PLAIN_FINDINGS.hasOwnProperty(id)) return PLAIN_FINDINGS[id];
  var colon = id.indexOf(":");
  if (colon !== -1 && PLAIN_FINDINGS.hasOwnProperty(id.slice(0, colon + 1))) {
    return PLAIN_FINDINGS[id.slice(0, colon + 1)];
  }
  return null;
}

/**
 * Plain-language title and tip for a finding, or null when the id is unknown
 * (callers then keep the daemon's wording).
 * @param {object} finding
 * @param {string} severity - lower-cased daemon severity
 * @param {string} [locale]
 * @returns {{title: string, tip: string}|null}
 */
function plainFindingText(finding, severity, locale) {
  var f = finding || {};
  var id = String(f.id || "");
  var entry = _plainEntry(id, severity);
  if (!entry) return null;
  var title = entry.title;
  var rawTitle = String(f.title || "");
  if (id.indexOf("cleanup_opportunity:") === 0) {
    var m = rawTitle.match(/^(.+?) reclaimable in (.+)$/);
    if (m) return { title: tr("%s can be freed in %s", [m[1], m[2]], locale), tip: tr(entry.tip, null, locale) };
  }
  if (title.indexOf("%s") !== -1) {
    var pm = rawTitle.match(/(\d+(?:\.\d+)?)\s*%/);
    if (!pm) return { title: tr(title.replace(/\s*\(%s\)/, "").replace(/\s*%s\s*/, " ").replace(/\s+/g, " ").trim(), null, locale), tip: tr(entry.tip, null, locale) };
    return { title: tr(title, [Math.round(Number(pm[1])) + "%"], locale), tip: tr(entry.tip, null, locale) };
  }
  return { title: tr(title, null, locale), tip: tr(entry.tip, null, locale) };
}

/**
 * Lists warning/critical findings (critical first) for the "ATTENTION" panel block.
 * Every item carries what the user can do: a short tip (the finding suggestion),
 * an optional main culprit line and an optional one-click action.
 * @param {object} doctorState - Parsed state.json
 * @param {number} [limit] - Max items shown collapsed (default 2)
 * @returns {{ items: Array<object>, extra: number, rest: Array<object> }}
 *   items: shown by default; rest: the remaining findings (revealed by "+N more")
 */
function attentionFindings(doctorState, limit) {
  var max = (typeof limit === "number" && limit >= 0) ? Math.floor(limit) : 2;
  var list = (doctorState && Array.isArray(doctorState.findings)) ? doctorState.findings : [];
  var crit = [];
  var warn = [];
  for (var i = 0; i < list.length; i++) {
    var f = list[i];
    if (!f) continue;
    var sev = String(f.severity || "").toLowerCase();
    if (sev !== "critical" && sev !== "warning") continue;
    var item = { id: String(f.id || ""), severity: sev, title: String(f.title || f.id || "") };
    item.tier = findingTier(f, sev);
    var plain = plainFindingText(f, sev);
    if (item.id === COREDUMP_FINDING_ID) {
      var lines = coredumpAttentionLines(f);
      item.summary = lines.summary;
      item.tip = lines.tip;
    } else {
      item.summary = culpritLine(f.evidence);
      item.tip = suggestionTip(f.suggestion);
    }
    if (plain) {
      item.title = plain.title;
      item.tip = plain.tip;
    }
    var actionId = findingActionId(f);
    item.actionId = actionId;
    item.dismissible = actionId !== "";
    item.actionKey = actionId ? ACTION_LABELS[actionId] : "";
    var viewId = findingViewActionId(f);
    item.viewActionId = viewId;
    item.viewActionKey = viewId ? VIEW_ACTIONS[viewId].label : "";
    (sev === "critical" ? crit : warn).push(item);
  }
  var all = crit.concat(warn);
  return { items: all.slice(0, max), extra: Math.max(0, all.length - max), rest: all.slice(max) };
}

// --- Generic finding actions (CLI `fix --only <id>`) -------------------------

// Actions the panel may trigger, with their button label key (I18n).
var ACTION_LABELS = {
  coredumps: "Dismiss crash reports",
  docker_cache: "Clean Docker",
  docker_volumes: "Clean Docker",
  pacman_cache: "Clean update downloads",
  journal: "Clean system logs",
  old_logs: "Clean old log files",
  user_cache: "Clean user cache"
};
// state.json may not publish action_ids yet: infer the action from the finding id.
var FINDING_DEFAULT_ACTION = { coredumps: "coredumps", docker: "docker_cache" };
var ACTION_ID_PATTERN = /^[a-z0-9_]+$/;

/**
 * Action id the panel offers for a finding, or "" (tip only).
 * @param {object} finding
 * @returns {string}
 */
function findingActionId(finding) {
  var f = finding || {};
  var ids = Array.isArray(f.action_ids) ? f.action_ids : [];
  for (var i = 0; i < ids.length; i++) {
    var id = String(ids[i]);
    if (ACTION_ID_PATTERN.test(id) && ACTION_LABELS.hasOwnProperty(id)) return id;
  }
  var fallback = FINDING_DEFAULT_ACTION[String(f.id || "")];
  return fallback || "";
}

// --- View actions: open something for the user to look at (no change made) ---
// Shell command run in the Omarchy floating terminal to list the biggest memory
// users, sorted by memory. Kept in one place; ORBITAL_DOCTOR_MEMORY_CMD overrides it
// at runtime (see Panel.qml).
var MEMORY_USERS_COMMAND = "top -o %MEM";

// id -> { label (I18n key), script (plugin helper) | panel (in-shell view) | command (shell) }
// "panel: usage" opens the in-shell usage view; MEMORY_USERS_COMMAND is the terminal fallback
// ("Open in terminal" in that view, overridable with ORBITAL_DOCTOR_MEMORY_CMD).
var VIEW_ACTIONS = {
  show_failed_services: { label: "Show failed services", script: "systemd-inspector.sh" },
  show_memory_users: { label: "See what is using memory", panel: "usage" }
};
// finding id -> view action id
var FINDING_VIEW_ACTION = {
  failed_services: "show_failed_services",
  failed_units: "show_failed_services",
  swap_activity: "show_memory_users",
  swap_usage: "show_memory_users",
  memory_usage: "show_memory_users",
  memory_pressure: "show_memory_users"
};

/**
 * View action id offered for a finding, or "".
 * @param {object} finding
 * @returns {string}
 */
function findingViewActionId(finding) {
  var id = String((finding && finding.id) || "");
  return FINDING_VIEW_ACTION.hasOwnProperty(id) ? FINDING_VIEW_ACTION[id] : "";
}

/**
 * What a view action runs: { script } (plugin helper script), { panel } (in-shell view) or
 * { command } (shell command line). Null for an unknown id so callers refuse to run it.
 * @param {string} viewId
 * @returns {{script?: string, panel?: string, command?: string}|null}
 */
function viewActionSpec(viewId) {
  var id = String(viewId || "");
  if (!VIEW_ACTIONS.hasOwnProperty(id)) return null;
  var a = VIEW_ACTIONS[id];
  if (a.script) return { script: a.script };
  if (a.panel) return { panel: a.panel };
  return { command: a.command };
}

/**
 * Single-quote a string for bash so semicolons, quotes, variables, and spaces
 * survive an outer `bash -lc` intact as one literal argument.
 * @param {string} value
 * @returns {string}
 */
function shellQuote(value) {
  return "'" + String(value === null || value === undefined ? "" : value).replace(/'/g, "'\\''") + "'";
}

/**
 * Build the `bar.run(...)` command line for `omarchy-launch-floating-terminal-with-presentation`
 * with `commandString` quoted as a single argument. Returns "" when blank.
 * @param {string} commandString
 * @returns {string}
 */
function floatingTerminalCommand(commandString) {
  var cmd = String(commandString === null || commandString === undefined ? "" : commandString).trim();
  if (!cmd) return "";
  return "omarchy-launch-floating-terminal-with-presentation " + shellQuote(cmd);
}

/**
 * argv of the CLI fix command for one action (JSON on stdout). Empty array
 * for an unknown action so callers can refuse to run it.
 * @param {string} actionId
 * @returns {string[]}
 */
function actionArgv(actionId) {
  var id = String(actionId || "");
  if (!ACTION_ID_PATTERN.test(id) || !ACTION_LABELS.hasOwnProperty(id)) return [];
  return ["omarchy-doctor", "fix", "--apply", "--yes", "--only", id, "--json"];
}

/**
 * Hint text from a suggestion: the full normalised text (backticks dropped,
 * whitespace collapsed). The panel clamps it to 3 lines with "Show more".
 * @param {string} suggestion
 * @returns {string}
 */
function suggestionTip(suggestion) {
  return String(suggestion || "").replace(/`/g, "").replace(/\s+/g, " ").trim();
}

/**
 * One-line main culprit from finding evidence, e.g. "vitest · 130% CPU".
 * Reads evidence.culprits (or top_processes / processes), tolerating absent or
 * malformed data. Empty string when nothing usable.
 * @param {object} evidence
 * @returns {string}
 */
function culpritLine(evidence) {
  var ev = (evidence && typeof evidence === "object") ? evidence : {};
  var list = null;
  var keys = ["culprits", "top_processes", "processes"];
  for (var k = 0; k < keys.length; k++) {
    if (Array.isArray(ev[keys[k]]) && ev[keys[k]].length > 0) { list = ev[keys[k]]; break; }
  }
  if (!list) return "";
  var c = list[0];
  if (typeof c === "string") return c;
  if (!c || typeof c !== "object") return "";
  var name = _basename(c.name || c.comm || c.command || c.executable || c.cmdline || "");
  name = name.split(" ")[0];
  if (!name) return "";
  var parts = [name];
  var cpu = Number(c.cpu_percent !== undefined ? c.cpu_percent : c.cpu);
  var mem = Number(c.mem_percent !== undefined ? c.mem_percent : c.memory_percent);
  var rss = Number(c.rss_bytes !== undefined ? c.rss_bytes : c.memory_bytes);
  if (isFinite(cpu) && cpu > 0) parts.push(Math.round(cpu) + "% CPU");
  if (isFinite(rss) && rss > 0) parts.push(formatBytes(rss) + " RAM");
  else if (isFinite(mem) && mem > 0) parts.push(Math.round(mem) + "% RAM");
  if (parts.length === 1 && c.state) parts.push(String(c.state));
  return parts.join(" · ");
}

// --- Coredump finding: detail lines and dismiss action -----------------------

var COREDUMP_FINDING_ID = "coredumps";
// CLI invocation of the dismiss action (JSON on stdout). One constant so the
// panel never builds the command inline.
var DISMISS_COREDUMPS_ARGV = ["omarchy-doctor", "fix", "--apply", "--yes", "--only", "coredumps", "--json"];
var COREDUMP_SUMMARY_MAX_GROUPS = 3;
var COREDUMP_SIGNALS_PER_GROUP = 2;
var COREDUMP_TIP_MAX_CHARS = 160;

function _basename(path) {
  var text = String(path || "");
  var idx = text.lastIndexOf("/");
  return idx === -1 ? text : text.slice(idx + 1);
}

/**
 * One-line per-executable summary, e.g. "chrome ×30 (SIGTRAP) · firefox ×2".
 * Reads evidence.by_executable only; empty string when unavailable.
 * @param {object} evidence - Evidence of the coredumps finding
 * @returns {string}
 */
function coredumpSummary(evidence) {
  var groups = (evidence && Array.isArray(evidence.by_executable)) ? evidence.by_executable : [];
  var parts = [];
  for (var i = 0; i < groups.length && parts.length < COREDUMP_SUMMARY_MAX_GROUPS; i++) {
    var g = groups[i];
    if (!g || !g.executable) continue;
    var part = _basename(g.executable) + " ×" + (Number(g.count) || 0);
    var signals = (g.signals && typeof g.signals === "object") ? Object.keys(g.signals) : [];
    if (signals.length > 0) part += " (" + signals.slice(0, COREDUMP_SIGNALS_PER_GROUP).join(", ") + ")";
    parts.push(part);
  }
  var text = parts.join(" · ");
  var more = groups.length - parts.length;
  if (text && more > 0) text += " +" + more;
  return text;
}

/**
 * Short hint from the finding suggestion: first sentence only (drops the
 * "Dismiss deletes ..." boilerplate, which the button already conveys).
 * @param {string} suggestion
 * @returns {string}
 */
function coredumpTip(suggestion) {
  var text = String(suggestion || "").replace(/\s+/g, " ").trim();
  if (!text) return "";
  var cut = text.search(/\.(\s|$)/);
  if (cut !== -1) text = text.slice(0, cut + 1);
  if (text.length > COREDUMP_TIP_MAX_CHARS) {
    text = text.slice(0, COREDUMP_TIP_MAX_CHARS - 1).replace(/\s+\S*$/, "") + "…";
  }
  return text;
}

/**
 * Detail lines shown under the coredumps item of the ATTENTION block.
 * @param {object} finding - Finding with optional evidence and suggestion
 * @returns {{summary: string, tip: string}}
 */
function coredumpAttentionLines(finding) {
  var f = finding || {};
  return { summary: coredumpSummary(f.evidence), tip: coredumpTip(f.suggestion) };
}

/**
 * Interprets the result of a `fix --only <id> --json` command. Never throws.
 * @param {number} exitCode - Process exit code
 * @param {string} stdoutText - Raw stdout (JSON document from --json)
 * @param {string} [actionId] - Action that ran (default "coredumps")
 * @param {string} [locale] - Optional locale override
 * @returns {{ok: boolean, message: string, removedCount?: number, freedHuman?: string}}
 */
function parseActionResult(exitCode, stdoutText, actionId, locale) {
  var id = actionId || COREDUMP_FINDING_ID;
  var dismiss = id === COREDUMP_FINDING_ID;
  var fail = function(suffix) {
    var base = dismiss ? "Dismiss failed" : "Action failed";
    return { ok: false, message: tr(suffix ? base + ": " + suffix : base, null, locale) };
  };
  var doc = null;
  var raw = String(stdoutText === null || stdoutText === undefined ? "" : stdoutText).trim();
  // Clean exit with no output: the command ran and had nothing to report.
  if (raw === "" && exitCode === 0) {
    return { ok: true, message: tr("Nothing to remove", null, locale), removedCount: 0, freedHuman: "" };
  }
  try {
    doc = JSON.parse(raw);
  } catch (err) {
    return fail(exitCode === 0 ? "invalid response" : "");
  }
  if (!doc || typeof doc !== "object" || Array.isArray(doc)) return fail("invalid response");
  var outcomes = Array.isArray(doc.outcomes) ? doc.outcomes : [];
  var outcome = null;
  for (var i = 0; i < outcomes.length; i++) {
    if (outcomes[i] && outcomes[i].action_id === id) { outcome = outcomes[i]; break; }
  }
  if (exitCode !== 0 || !outcome || outcome.success !== true) {
    var why = outcome ? (String(outcome.skipped_reason || "") + " " + String(outcome.message || "")) : "";
    if (/sudo|password|sudoers|root/i.test(why)) {
      return { ok: false, message: tr(dismiss ? "Dismiss needs administrator permission" : "Action needs administrator permission", null, locale) };
    }
    return fail("");
  }
  var details = (outcome.details && typeof outcome.details === "object") ? outcome.details : {};
  var removed = Number(details.removed_count);
  if (!isFinite(removed) || removed < 0) removed = 0;
  var freedBytes = Number(outcome.freed_bytes !== undefined ? outcome.freed_bytes : details.freed_bytes);
  var freed = String(details.freed_human || formatBytes(isFinite(freedBytes) ? freedBytes : 0));
  if (removed === 0) {
    // Actions that free space without a removed_count (docker prune, caches).
    if (isFinite(freedBytes) && freedBytes > 0) {
      return { ok: true, message: tr("%s freed", [freed], locale), removedCount: 0, freedHuman: freed };
    }
    return { ok: true, message: tr("Nothing to remove", null, locale), removedCount: 0, freedHuman: "" };
  }
  return {
    ok: true,
    message: tr("%s removed · %s freed", [removed, freed], locale),
    removedCount: removed,
    freedHuman: freed
  };
}

/** Coredump dismiss result (kept for compatibility). */
function parseDismissResult(exitCode, stdoutText, locale) {
  return parseActionResult(exitCode, stdoutText, COREDUMP_FINDING_ID, locale);
}

var RESOURCE_AREAS = ["disk", "memory", "ram", "zram", "swap", "cpu", "io", "psi", "pressure", "resource", "resources"];
var INTEGRITY_AREAS = ["systemd", "units", "smart", "hardware", "integrity", "storage_health"];

function severityRank(sev) {
  return sev === "critical" ? 2 : (sev === "warning" ? 1 : 0);
}

function rankToSeverity(rank) {
  return rank >= 2 ? "critical" : (rank === 1 ? "warning" : "ok");
}

// Worst severity among findings whose category/area belongs to the given area list.
function findingsRank(doctorState, areas) {
  var list = (doctorState && Array.isArray(doctorState.findings)) ? doctorState.findings : [];
  var worst = 0;
  for (var i = 0; i < list.length; i++) {
    var f = list[i];
    if (!f) continue;
    var tag = String(f.area || f.category || "").toLowerCase();
    if (areas.indexOf(tag) < 0) continue;
    worst = Math.max(worst, severityRank(String(f.severity || "").toLowerCase()));
  }
  return worst;
}

function psiAvg10(psi, key) {
  var block = psi && psi[key];
  if (!block) return null;
  if (block.some && typeof block.some.avg10 === "number") return block.some.avg10;
  if (typeof block.some_avg10 === "number") return block.some_avg10;
  return null;
}

/** True when a recent_actions entry reports a failure (success:false or a failed status). */
function actionFailed(action) {
  var a = action || {};
  if (a.success === false) return true;
  var status = String(a.status || a.outcome || "").toLowerCase();
  return status === "failed" || status === "error";
}

/**
 * Derives the state and the one-line collapsed summary of each collapsible panel section.
 * Warning and critical limits come from criticalLimits (daemon `thresholds`, PSI warning derived).
 * The header status (resolveStatus) is not affected.
 * @param {object|null} doctorState - Parsed state.json
 * @param {number} [nowEpochMs] - Current timestamp (relative time of the last action)
 * @param {string} [locale] - Optional locale override
 * @returns {{ resources: object, actions: object, integrity: object }} each with
 *   { state: "ok"|"info"|"warning"|"critical", summary: string, defaultExpanded: boolean }
 */
function sectionStates(doctorState, nowEpochMs, locale) {
  var st = doctorState || {};
  var metrics = st.metrics || {};
  var limits = criticalLimits(st);

  // ---- Resources & pressure ----
  var rank = findingsRank(st, RESOURCE_AREAS);
  var disk = metrics.disk || null;
  var diskPcts = [];
  if (disk && typeof disk.percent_used === "number") diskPcts.push(disk.percent_used);
  if (disk && Array.isArray(disk.partitions)) {
    for (var p = 0; p < disk.partitions.length; p++) {
      if (disk.partitions[p] && typeof disk.partitions[p].percent_used === "number") {
        diskPcts.push(disk.partitions[p].percent_used);
      }
    }
  }
  for (var d = 0; d < diskPcts.length; d++) {
    if (diskPcts[d] >= limits.diskCritical) rank = Math.max(rank, 2);
    else if (diskPcts[d] >= limits.diskWarn) rank = Math.max(rank, 1);
  }
  var psiLimits = { cpu: limits.cpuPsi, memory: limits.memPsi, io: limits.ioPsi };
  var psiWarns = { cpu: limits.cpuPsiWarn, memory: limits.memPsiWarn, io: limits.ioPsiWarn };
  var psiRank = 0;
  for (var key in psiLimits) {
    var v = psiAvg10(metrics.psi, key);
    if (v === null) continue;
    if (v >= psiLimits[key]) psiRank = Math.max(psiRank, 2);
    else if (v >= psiWarns[key]) psiRank = Math.max(psiRank, 1);
  }
  rank = Math.max(rank, psiRank);

  var mem = metrics.memory && typeof metrics.memory.percent_used === "number" ? metrics.memory.percent_used : null;
  if (mem !== null) rank = Math.max(rank, severityRank(barTier(mem, limits.memWarn, limits.memCrit)));

  var resParts = [];
  if (disk && typeof disk.percent_used === "number") {
    resParts.push(tr("Disk %s", [Math.round(disk.percent_used) + "%"], locale));
  }
  if (metrics.memory && typeof metrics.memory.percent_used === "number") {
    resParts.push(tr("RAM %s", [Math.round(metrics.memory.percent_used) + "%"], locale));
  }
  // Healthy PSI adds nothing to the one-line summary; only flag it when it is elevated.
  if (metrics.psi && psiRank > 0) {
    resParts.push(tr("System busy", null, locale));
  }
  var resources = {
    state: rankToSeverity(rank),
    summary: resParts.length ? resParts.join(" · ") : tr("N/D", null, locale)
  };

  // ---- Integrity & hardware ----
  var irank = findingsRank(st, INTEGRITY_AREAS);
  var failed = Array.isArray(st.failed_units) ? st.failed_units : [];
  if (failed.length > 0) {
    var list = Array.isArray(st.findings) ? st.findings : [];
    var hasCrit = false;
    for (var i = 0; i < list.length; i++) {
      if (list[i] && list[i].severity === "critical") hasCrit = true;
    }
    // Mirrors resolveStatus: a warning-only daemon verdict keeps failed units at warning.
    irank = Math.max(irank, (st.status === "warning" && list.length > 0 && !hasCrit) ? 1 : 2);
  }
  var smart = smartStatusSummary(st.smart, locale);
  if (smart.critical) irank = Math.max(irank, 2);
  else if (smart.warning) irank = Math.max(irank, 1);

  var intParts = [failed.length === 0
    ? tr("System services ok", null, locale)
    : trn(failed.length, "%d service failed", "%d services failed", [failed.length], locale)];
  if (smart.available && smart.devices.length > 0) {
    var bad = smart.devices.filter(function(dev) { return !dev.ok; }).length;
    var n = smart.devices.length;
    intParts.push(bad === 0
      ? tr(n === 1 ? "%d disk ok" : "%d disks ok", [n], locale)
      : tr(bad === 1 ? "%d disk alert" : "%d disks alert", [bad], locale));
  } else {
    intParts.push(tr("Disk health n/a", null, locale));
  }
  var integrity = { state: rankToSeverity(irank), summary: intParts.join(" · ") };

  // ---- Recent automatic actions (informational, always starts collapsed) ----
  // State follows the latest action: success -> ok (check), failure -> warning,
  // no actions yet -> info (neutral glyph).
  var acts = Array.isArray(st.recent_actions) ? st.recent_actions : [];
  var actions = {
    state: acts.length === 0 ? "info" : (actionFailed(acts[0]) ? "warning" : "ok"),
    summary: acts.length === 0
      ? tr("No actions", null, locale)
      : tr(acts.length === 1 ? "%d action · %s" : "%d actions · %s",
          [acts.length, relativeTime(acts[0] && acts[0].timestamp, nowEpochMs, locale)], locale)
  };

  resources.defaultExpanded = resources.state !== "ok";
  integrity.defaultExpanded = integrity.state !== "ok";
  actions.defaultExpanded = false;
  return { resources: resources, actions: actions, integrity: integrity };
}

// =============================================================================
// Usage panel: "what is using memory and CPU" (design/doctor-usage-panel.md)
// Everything below is pure (no Qt, no clock, no I/O) so Node can test it.
// =============================================================================

// --- Named constants (none of these live in QML) ---
var USAGE_SCHEMA_VERSION = 1;
var USAGE_REFRESH_MS = 3000;          // collector cadence while the panel is open and not paused
var USAGE_TIMEOUT_MS = 4000;          // a collector run is killed after this
var USAGE_SLOW_MS = 1500;             // a run slower than this drops PSS sampling for the session
var USAGE_PSS_EVERY = 5;              // PSS on the 1st run and every 5th one; RSS (scaled) in between
var USAGE_DETAIL_PROCESS_LIMIT = 8;   // processes listed in an expanded row
var USAGE_STALE_AFTER_MS = 6000;      // failed refresh + data older than this = "stale" (2 x refresh)
var USAGE_JUST_NOW_MS = 2000;         // "Updated just now" below this age
var USAGE_PANEL_WIDTH = 540;          // design px at shell base 12 (scaled with Style.space)
var DOCTOR_PANEL_WIDTH = 440;         // the Doctor card, same scale
var USAGE_SIDE_GAP = 8;               // gap between the two cards when side by side (Style.space)
var USAGE_ROW_HEIGHT = 42;            // collapsed program row, px
var USAGE_HEADING_HEIGHT = 28;        // column heading row, px
var USAGE_LIST_MIN_ROWS = 4;          // below heading + this many rows the summary compacts
var USAGE_MEMORY_COLUMN_WIDTH = 90;   // value columns are fixed px, not scaled: digits do not shrink with the theme
var USAGE_CPU_COLUMN_WIDTH = 74;
var USAGE_ACTION_COLUMN_WIDTH = 62;
var USAGE_PROC_MEMORY_COLUMN_WIDTH = 66;
var USAGE_PROC_CPU_COLUMN_WIDTH = 56;
var USAGE_PROC_ID_COLUMN_WIDTH = 68;  // fits 7-digit PIDs with margin from CPU and Close
var USAGE_PROC_COLUMN_GAP = 8;        // gap between columns in the expanded process table
var USAGE_HOVER_TIP_DELAY_MS = 500;
var USAGE_SORT_KEYS = ["name", "memory", "cpu"];
var USAGE_DEFAULT_SORT = { key: "memory", dir: "desc" };
var USAGE_TERMINATE_SCRIPT = "scripts/usage-terminate.py";
var USAGE_TERMINATE_SIGNAL_TERM = "TERM";
var USAGE_TERMINATE_SIGNAL_KILL = "KILL";
var USAGE_TERMINATE_WAIT_MS = 5000;     // polite wait after SIGTERM before offering Force quit
var USAGE_TERMINATE_TIMEOUT_MS = 10000; // Process timeout (wait + buffer)
var USAGE_TERMINATE_CONFIRM_MS = 6000;  // inline confirmation cancels itself after 6 s
var USAGE_TERMINATE_DONE_MS = 4000;     // brief result feedback ("Closed N" / "Restarted by ...") for 4 s
// Protected desktop-session and monitor processes (lowercase names; keep aligned with scripts/usage-terminate.py).
var USAGE_PROTECTED_EXES = [
  "hyprland",
  "quickshell",
  "systemd",
  "pipewire",
  "wireplumber",
  "dbus-daemon",
  "usage-terminate.py",
  "usage-snapshot.py"
];
var USAGE_PROTECTED_COMMS = [
  "hyprland",
  "quickshell",
  "systemd",
  "pipewire",
  "wireplumber",
  "dbus-daemon",
  "usage-terminate",
  "usage-snapshot"
];
var USAGE_PROTECTED_UNIT_PREFIXES = [
  "hyprland",
  "quickshell",
  "systemd",
  "pipewire",
  "wireplumber",
  "dbus"
];
// Named constants for user systemd service control (no sudo).
var USAGE_SERVICE_CMD = "systemctl";
var USAGE_SERVICE_SCOPE_FLAG = "--user";
var USAGE_SERVICE_STOP_VERB = "stop";
var USAGE_SERVICE_START_VERB = "start";
var USAGE_SERVICE_SHOW_VERB = "show";
var USAGE_SERVICE_UNIT_REGEX = /^[A-Za-z0-9:_.@-]+\.service$/;
var USAGE_STOP_SERVICE_POLL_MS = 500;
var USAGE_STOP_SERVICE_MAX_TIMEOUT_MS = 120000;
var USAGE_STOP_SERVICE_DONE_MS = 15000;
var USAGE_START_SERVICE_TIMEOUT_MS = 20000;

// Executable (lower case, cleaned) -> plain-language name (I18n key; proper names stay as they are)
var USAGE_APP_NAMES = {
  "chrome": "Google Chrome",
  "google-chrome": "Google Chrome",
  "chromium": "Chromium",
  "brave": "Brave",
  "firefox": "Firefox",
  "claude": "Claude Code",
  "opencode": "OpenCode",
  "codex": "Codex",
  "dockerd": "Docker engine",
  "containerd": "Container runtime",
  "containerd-shim": "Container helpers",
  "docker-proxy": "Container network helpers",
  "postgres": "PostgreSQL",
  "redis-server": "Redis",
  "nginx": "Nginx web server",
  "steamwebhelper": "Steam web helper",
  "node": "Node.js",
  "bun": "Bun",
  "uvicorn": "Uvicorn (Python web server)",
  "quickshell": "Quickshell (desktop shell)",
  "hyprland": "Hyprland",
  "xwayland": "Xwayland",
  "foot": "Terminal (foot)",
  "pipewire": "Audio server (pipewire)",
  "wireplumber": "Audio session manager (wireplumber)",
  "systemd-journald": "System journal",
  "networkmanager": "Network Manager",
  "bash": "Shell (bash)",
  "zsh": "Shell (zsh)",
  "fish": "Shell (fish)",
  "code": "Visual Studio Code",
  "electron": "Electron app",
  "slack": "Slack",
  "spotify": "Spotify",
  "discord": "Discord"
};

// Process role reported by the collector -> label (I18n key)
var USAGE_ROLE_LABELS = {
  "renderer": "Tab or extension",
  "gpu-process": "GPU process",
  "network": "Network service",
  "utility": "Helper process",
  "zygote": "Process launcher",
  "crashpad-handler": "Crash reporter"
};

// --- Parsing and validation of the collector answer ---

function _num(value, fallback) {
  var n = Number(value);
  return isFinite(n) ? n : fallback;
}

/**
 * Parses and validates one collector answer. Never throws.
 * @param {string} rawText
 * @returns {{ok: boolean, snapshot?: object, kind?: "invalid"}}
 */
function parseUsageSnapshot(rawText) {
  var data;
  try {
    data = JSON.parse(String(rawText === undefined || rawText === null ? "" : rawText));
  } catch (e) {
    return { ok: false, kind: "invalid" };
  }
  if (!data || typeof data !== "object" || Array.isArray(data)) return { ok: false, kind: "invalid" };
  if (data.schema_version !== USAGE_SCHEMA_VERSION) return { ok: false, kind: "invalid" };
  var memory = data.memory;
  if (!memory || !(_num(memory.total, 0) > 0) || !isFinite(Number(memory.available))) return { ok: false, kind: "invalid" };
  var zram = data.zram || {};
  var cpu = data.cpu || {};
  var processes = Array.isArray(data.processes) ? data.processes : [];
  return {
    ok: true,
    snapshot: {
      takenAtMs: _num(data.taken_at_ms, 0),
      cores: Math.max(1, Math.round(_num(data.cores, 1))),
      pssSampled: data.pss_sampled === true,
      memory: { total: Number(memory.total), available: Math.max(0, Number(memory.available)) },
      zram: { memUsedTotal: Math.max(0, _num(zram.mem_used_total, 0)), origDataSize: Math.max(0, _num(zram.orig_data_size, 0)) },
      cpu: { busyTicks: Math.max(0, _num(cpu.busy_ticks, 0)), totalTicks: Math.max(0, _num(cpu.total_ticks, 0)) },
      processes: processes.filter(function(p) {
        return p && typeof p === "object" && isFinite(Number(p.pid)) && typeof p.exe === "string";
      }).map(function(p) {
        return {
          pid: Number(p.pid),
          startTicks: _num(p.start_ticks, 0),
          exe: p.exe,
          comm: typeof p.comm === "string" ? p.comm : p.exe,
          unit: typeof p.unit === "string" ? p.unit : "",
          role: typeof p.role === "string" ? p.role : null,
          pss: p.pss === null || p.pss === undefined ? null : Math.max(0, _num(p.pss, 0)),
          swapPss: p.swap_pss === null || p.swap_pss === undefined ? null : Math.max(0, _num(p.swap_pss, 0)),
          rss: Math.max(0, _num(p.rss, 0)),
          cpuTicks: Math.max(0, _num(p.cpu_ticks, 0))
        };
      })
    }
  };
}

// --- Collector scheduling ---

/**
 * Arguments of the Nth collector run (0-based): PSS on the first run and every USAGE_PSS_EVERY-th,
 * RSS only in between and for the whole session once a run was too slow.
 * @param {number} runIndex
 * @param {boolean} pssDisabled
 * @returns {string[]}
 */
function usageCollectorArgs(runIndex, pssDisabled) {
  if (pssDisabled) return [];
  return Number(runIndex) % USAGE_PSS_EVERY === 0 ? ["--pss"] : [];
}

/** True when a run took long enough that PSS sampling should stop for the session. */
function usageRunTooSlow(durationMs) {
  return Number(durationMs) > USAGE_SLOW_MS;
}

/**
 * The collector runs only while the usage view is on screen, the Doctor is open and updates are
 * not paused. Never overlapping: a tick is skipped while the previous run is still going.
 */
function usageCollectorShouldRun(flags) {
  var f = flags || {};
  return f.opened === true && f.usageOpen === true && f.paused !== true;
}

/** Whether a tick may start a run now. */
function usageMayStartRun(flags) {
  var f = flags || {};
  return usageCollectorShouldRun(f) && f.running !== true;
}

// --- Names ---

function _cleanExe(exe) {
  var s = String(exe || "").replace(/^\.+/, "").replace(/-wrap(p(e(d)?)?)?$/, "").replace(/\.exe$/i, "");
  return s;
}

/** Grouping key of an executable: cleaned and lower case. */
function usageProgramKey(exe) {
  return _cleanExe(exe).toLowerCase();
}

/** Plain-language program name: alias, else the cleaned executable with a capital first letter. */
function usageProgramName(exe, locale) {
  var cleaned = _cleanExe(exe);
  var key = cleaned.toLowerCase();
  if (USAGE_APP_NAMES.hasOwnProperty(key)) return tr(USAGE_APP_NAMES[key], undefined, locale);
  if (!cleaned) return String(exe || "");
  return cleaned.charAt(0).toUpperCase() + cleaned.slice(1);
}

/** Process label: role from a known flag, else the process name. */
function usageProcessLabel(proc, locale) {
  var role = proc && proc.role ? String(proc.role) : "";
  if (role && USAGE_ROLE_LABELS.hasOwnProperty(role)) return tr(USAGE_ROLE_LABELS[role], undefined, locale);
  return String((proc && (proc.comm || proc.exe)) || "");
}

// --- Memory per process: PSS with RSS scaling between PSS samples ---

function _procKey(p) {
  return p.pid + ":" + p.startTicks;
}

/**
 * Resolves the memory of every process. On a PSS run the value is the PSS (and the PSS/RSS ratio is
 * remembered); on an RSS-only run the fresh RSS is scaled by the last ratio. Without a ratio (new
 * process, or PSS unreadable) the RSS is used and the row is marked estimated (`~`).
 * @param {object} snapshot parsed snapshot
 * @param {object} memo per-process memory from the previous call ({} the first time)
 * @param {{pssDisabled?: boolean}} [options]
 * @returns {{processes: object[], memo: object}}
 */
function resolveUsageMemory(snapshot, memo, options) {
  var prev = memo || {};
  var next = {};
  var forceEstimated = !!(options && options.pssDisabled);
  var out = snapshot.processes.map(function(p) {
    var key = _procKey(p);
    var old = prev[key] || null;
    var entry = { ratio: old ? old.ratio : null, swap: old ? old.swap : 0, role: old ? old.role : "" };
    var bytes;
    var estimated;
    if (snapshot.pssSampled) {
      if (p.pss !== null) {
        bytes = p.pss;
        estimated = false;
        entry.ratio = p.rss > 0 ? p.pss / p.rss : 1;
      } else {
        bytes = p.rss;
        estimated = true;
        entry.ratio = null;
      }
      entry.swap = p.swapPss !== null ? p.swapPss : 0;
    } else if (entry.ratio !== null) {
      bytes = p.rss * entry.ratio;
      estimated = false;
    } else {
      bytes = p.rss;
      estimated = true;
    }
    if (p.role !== null) entry.role = p.role;
    next[key] = entry;
    return {
      pid: p.pid, startTicks: p.startTicks, exe: p.exe, comm: p.comm, unit: p.unit || "", role: entry.role,
      memoryBytes: bytes, swappedBytes: entry.swap, estimated: estimated || forceEstimated,
      cpuTicks: p.cpuTicks, key: key
    };
  });
  return { processes: out, memo: next };
}

// --- CPU: diff of two snapshots ---

/**
 * Share of the WHOLE computer (0-100) per process and for the system, from two snapshots. Keyed by
 * pid + start time, so a reused pid is a new process; a process that appeared since the previous
 * snapshot counts all its ticks; one that exited contributes nothing.
 * @returns {{measuring: boolean, shares: object, busyPercent: number|null}}
 */
function usageCpuShares(snapshot, previous) {
  if (!previous) return { measuring: true, shares: {}, busyPercent: null };
  var total = snapshot.cpu.totalTicks - previous.cpu.totalTicks;
  if (!(total > 0)) return { measuring: true, shares: {}, busyPercent: null };
  var before = {};
  previous.processes.forEach(function(p) { before[_procKey(p)] = p.cpuTicks; });
  var shares = {};
  snapshot.processes.forEach(function(p) {
    var key = _procKey(p);
    var delta = before.hasOwnProperty(key) ? p.cpuTicks - before[key] : p.cpuTicks;
    shares[key] = Math.min(100, Math.max(0, delta / total * 100));
  });
  var busy = (snapshot.cpu.busyTicks - previous.cpu.busyTicks) / total * 100;
  return { measuring: false, shares: shares, busyPercent: Math.min(100, Math.max(0, busy)) };
}

// --- Grouping into programs ---

/**
 * Programs for the list, one per executable, plus the summary.
 * @param {object} snapshot parsed snapshot (parseUsageSnapshot().snapshot)
 * @param {object|null} previous the snapshot before it (null: CPU is measuring)
 * @param {object} [memo] memory memo returned by the previous call
 * @param {{pssDisabled?: boolean, limits?: object, locale?: string}} [options]
 * @returns {{programs: object[], summary: object, measuring: boolean, memo: object}}
 */
function groupUsage(snapshot, previous, memo, options) {
  var opts = options || {};
  var resolved = resolveUsageMemory(snapshot, memo, opts);
  var cpu = usageCpuShares(snapshot, previous);
  var groups = {};
  var list = [];
  resolved.processes.forEach(function(p) {
    if (!p.exe) return; // kernel threads fall into "System"
    var key = usageProgramKey(p.exe);
    var g = groups[key];
    if (!g) {
      g = {
        key: key, exe: p.exe, name: usageProgramName(p.exe, opts.locale), processCount: 0,
        memoryBytes: 0, cpuPercent: cpu.measuring ? null : 0, swappedBytes: 0, estimated: false,
        units: [], isProtected: false, processes: []
      };
      groups[key] = g;
      list.push(g);
    }
    var share = cpu.measuring ? null : (cpu.shares[p.key] || 0);
    var procUnit = p.unit ? String(p.unit) : "";
    var procProtected = isUsageProcessProtected(p);
    g.processCount += 1;
    g.memoryBytes += p.memoryBytes;
    g.swappedBytes += p.swappedBytes;
    if (share !== null) g.cpuPercent += share;
    if (p.estimated) g.estimated = true;
    if (procUnit && g.units.indexOf(procUnit) === -1) g.units.push(procUnit);
    if (procProtected) g.isProtected = true;
    g.processes.push({
      pid: p.pid, startTicks: p.startTicks, exe: p.exe, label: usageProcessLabel(p, opts.locale), role: p.role, comm: p.comm,
      unit: procUnit, isProtected: procProtected,
      memoryBytes: p.memoryBytes, cpuPercent: share, swappedBytes: p.swappedBytes, estimated: p.estimated
    });
  });
  list.forEach(function(g) { g.units.sort(); });
  return {
    programs: list,
    summary: usageSummary(snapshot, list, cpu, opts.limits),
    measuring: cpu.measuring,
    memo: resolved.memo
  };
}

// --- Sorting ---

/** Default direction of a column: names A to Z, numbers high to low. */
function defaultSortDirection(key) {
  return key === "name" ? "asc" : "desc";
}

/**
 * Sort state after the user clicks a heading: another column starts in its default direction, the
 * active one flips.
 * @param {{key: string, dir: string}} current
 * @param {string} key
 */
function nextUsageSort(current, key) {
  if (USAGE_SORT_KEYS.indexOf(key) === -1) return { key: current.key, dir: current.dir };
  if (current && current.key === key) return { key: key, dir: current.dir === "asc" ? "desc" : "asc" };
  return { key: key, dir: defaultSortDirection(key) };
}

function _nameCompare(a, b) {
  var x = String(a).toLowerCase();
  var y = String(b).toLowerCase();
  if (x === y) return 0;
  return x.localeCompare(y);
}

function _valueOf(item, key) {
  if (key === "memory") return item.memoryBytes || 0;
  if (key === "cpu") return item.cpuPercent === null || item.cpuPercent === undefined ? 0 : item.cpuPercent;
  return 0;
}

/**
 * Programs sorted by one column. Ties always break by name A to Z (never flipped), then by key, so
 * the order is deterministic. Returns a new array.
 */
function sortUsage(programs, key, dir) {
  var sign = dir === "asc" ? 1 : -1;
  return programs.slice().sort(function(a, b) {
    var r = key === "name" ? _nameCompare(a.name, b.name) * sign : (_valueOf(a, key) - _valueOf(b, key)) * sign;
    if (r !== 0) return r;
    r = _nameCompare(a.name, b.name);
    if (r !== 0) return r;
    return a.key < b.key ? -1 : (a.key > b.key ? 1 : 0);
  });
}

/** Processes of an expanded program by the same key (Name sorts by label); ties by label, then pid. */
function sortUsageProcesses(processes, key, dir) {
  var sign = dir === "asc" ? 1 : -1;
  return processes.slice().sort(function(a, b) {
    var r = key === "name" ? _nameCompare(a.label, b.label) * sign : (_valueOf(a, key) - _valueOf(b, key)) * sign;
    if (r !== 0) return r;
    r = _nameCompare(a.label, b.label);
    if (r !== 0) return r;
    return a.pid - b.pid;
  });
}

/**
 * Expanded detail of a program: the processes to list (at most `limit`) and what is left.
 * @returns {{shown: object[], moreCount: number, moreBytes: number}}
 */
function usageDetail(program, key, dir, limit) {
  var cap = limit === undefined ? USAGE_DETAIL_PROCESS_LIMIT : limit;
  var sorted = sortUsageProcesses(program.processes, key, dir);
  var shown = sorted.slice(0, cap);
  var rest = sorted.slice(cap);
  return {
    shown: shown,
    moreCount: rest.length,
    moreBytes: rest.reduce(function(sum, p) { return sum + p.memoryBytes; }, 0)
  };
}

/**
 * Order of the list as program keys. Values update in place on every refresh, but the ORDER is only
 * recomputed when it is not frozen (pointer over the list or a row focused); programs that appear
 * while frozen go to the end, programs that vanished drop out.
 * @param {object[]} programs
 * @param {{key: string, dir: string}} sort
 * @param {string[]|null} previousOrder
 * @param {boolean} frozen
 * @returns {string[]}
 */
function resolveUsageOrder(programs, sort, previousOrder, frozen) {
  var sorted = sortUsage(programs, sort.key, sort.dir).map(function(p) { return p.key; });
  if (!frozen || !previousOrder || previousOrder.length === 0) return sorted;
  var present = {};
  programs.forEach(function(p) { present[p.key] = true; });
  var kept = previousOrder.filter(function(k) { return present[k] === true; });
  var seen = {};
  kept.forEach(function(k) { seen[k] = true; });
  return kept.concat(sorted.filter(function(k) { return seen[k] !== true; }));
}

/** Programs in the given key order (unknown keys skipped, missing ones appended in input order). */
function applyUsageOrder(programs, order) {
  var byKey = {};
  programs.forEach(function(p) { byKey[p.key] = p; });
  var out = [];
  var used = {};
  order.forEach(function(k) {
    if (byKey[k] && !used[k]) { out.push(byKey[k]); used[k] = true; }
  });
  programs.forEach(function(p) { if (!used[p.key]) out.push(p); });
  return out;
}

// --- Summary ---

/**
 * Memory and CPU totals. Used = total - available (the same definition as the Doctor's Memory bar),
 * split into Programs (sum of the program values), Compressed memory (real RAM cost of zram) and
 * System (the rest, never below 0). `fractions` are shares of total RAM for the bar, clipped so the
 * three segments never exceed the used part; the byte values are always the real ones.
 * @param {object} snapshot
 * @param {object[]} programs
 * @param {{busyPercent: number|null}} cpu
 * @param {object} [limits] Model.criticalLimits()
 */
function usageSummary(snapshot, programs, cpu, limits) {
  var total = snapshot.memory.total;
  var used = Math.max(0, total - snapshot.memory.available);
  var programsBytes = programs.reduce(function(sum, p) { return sum + p.memoryBytes; }, 0);
  var compressed = snapshot.zram.memUsedTotal;
  var system = Math.max(0, used - programsBytes - compressed);
  var usedPercent = total > 0 ? used / total * 100 : 0;
  var room = used;
  var fProg = Math.min(programsBytes, room);
  room -= fProg;
  var fComp = Math.min(compressed, room);
  room -= fComp;
  var fSys = Math.min(system, room);
  var lim = limits || criticalLimits(null);
  return {
    totalBytes: total,
    usedBytes: used,
    availableBytes: snapshot.memory.available,
    usedPercent: usedPercent,
    tier: barTier(usedPercent, lim.memWarn, lim.memCrit),
    programsBytes: programsBytes,
    compressedBytes: compressed,
    compressedDataBytes: snapshot.zram.origDataSize,
    systemBytes: system,
    freeBytes: snapshot.memory.available,
    fractions: { programs: fProg / total, compressed: fComp / total, system: fSys / total },
    cpuBusyPercent: cpu && cpu.busyPercent !== undefined ? cpu.busyPercent : null,
    cores: snapshot.cores,
    anyEstimated: programs.some(function(p) { return p.estimated; })
  };
}

/** Tier of a usage percentage against the Doctor's limits (same rule as every other bar). */
function usageTier(percent, warn, crit) {
  return barTier(percent, warn, crit);
}

// --- Formatting ---

/** "2.40 GiB" from 1 GiB up, "793 MiB" below; `~` prefix when the value is an estimate. */
function formatUsageBytes(bytes, estimated) {
  var n = Number(bytes);
  if (!isFinite(n) || n < 0) n = 0;
  var gib = 1024 * 1024 * 1024;
  var mib = 1024 * 1024;
  var text = n >= gib ? (n / gib).toFixed(2) + " GiB" : Math.round(n / mib) + " MiB";
  return (estimated ? "~" : "") + text;
}

/** One-decimal GiB for the summary ("12.8 GiB"). */
function formatUsageGiB(bytes) {
  var n = Number(bytes);
  if (!isFinite(n) || n < 0) n = 0;
  return (n / (1024 * 1024 * 1024)).toFixed(1) + " GiB";
}

/** "22.8%", "<0.1%" for a trace, "…" while measuring. */
function formatUsageCpu(percent) {
  if (percent === null || percent === undefined || isNaN(percent)) return "…";
  var p = Number(percent);
  if (p > 0 && p < 0.05) return "<0.1%";
  return Math.max(0, p).toFixed(1) + "%";
}

/** "38% busy · 4 cores" (percent rounded, "…" while measuring). */
function usageCpuSummaryText(busyPercent, cores, locale) {
  var pct = busyPercent === null || busyPercent === undefined || isNaN(busyPercent) ? "\u2026" : Math.round(busyPercent) + "%";
  return trn(cores, "%s busy \u00b7 %d core", "%s busy \u00b7 %d cores", [pct, cores], locale);
}

/** "12.8 GiB of 15.5 GiB in use (82%)"; `pct` is placed as given so the view can colour it. */
function usageMemorySummaryText(summary, pctMarkup, locale) {
  return tr("%s of %s in use (%s)", [formatUsageGiB(summary.usedBytes), formatUsageGiB(summary.totalBytes),
    pctMarkup === undefined ? Math.round(summary.usedPercent) + "%" : pctMarkup], locale);
}

/** Accessible description of the stacked memory bar (colour and stripes are never the only cue). */
function usageMemoryBarName(summary, locale) {
  return tr("Memory use: programs %s, compressed memory %s, system %s, free %s",
    [formatUsageGiB(summary.programsBytes), formatUsageGiB(summary.compressedBytes),
     formatUsageGiB(summary.systemBytes), formatUsageGiB(summary.freeBytes)], locale);
}

/** "38 processes" / "1 process". */
function usageProcessCountText(n, locale) {
  return trn(n, "%d process", "%d processes", [n], locale);
}

/** Share of the biggest value in a column, for the row bars (min 0, max 100; 0 when nothing to compare). */
function usageBarPercent(value, maxValue) {
  var v = Number(value);
  var m = Number(maxValue);
  if (!isFinite(v) || !isFinite(m) || m <= 0 || v <= 0) return 0;
  return Math.min(100, v / m * 100);
}

/** Biggest memory and CPU of the list, the reference of the row bars. */
function usageColumnMaxima(programs) {
  var mem = 0;
  var cpu = 0;
  programs.forEach(function(p) {
    if (p.memoryBytes > mem) mem = p.memoryBytes;
    if (p.cpuPercent !== null && p.cpuPercent > cpu) cpu = p.cpuPercent;
  });
  return { memory: mem, cpu: cpu };
}

// --- Compressed-memory wording (shared by the usage panel and the Doctor row: one term, "compressed memory") ---

/**
 * Below this much RAM used by zram the Doctor row says "Not in use": a figure like "0.0 GiB" would
 * only be noise (a nearly empty zram still holds a few dozen MiB after boot).
 */
var COMPRESSED_MEMORY_NEGLIGIBLE_BYTES = 64 * 1024 * 1024;

/** "18.9 MiB" under 1 GiB (never a misleading "0.0 GiB"), one-decimal GiB from there up. */
function formatCompressedAmount(bytes) {
  var n = Number(bytes);
  if (!isFinite(n) || n < 0) n = 0;
  var mib = 1024 * 1024;
  if (n < 1024 * mib) return (n / mib).toFixed(1) + " MiB";
  return formatUsageGiB(n);
}

/** The sentence under the legend, exactly as in the spec. */
function usageCompressedSentence(summary, locale) {
  return tr("Compressed memory: %s of RAM, holding %s of data (idle programs, squeezed). Already counted above, not extra.",
    [formatCompressedAmount(summary.compressedBytes), formatCompressedAmount(summary.compressedDataBytes)], locale);
}

/**
 * What the Doctor's "Compressed memory" row shows. The headline is the RAM the squeezed programs
 * really occupy (already inside "Memory"), never a share of the total RAM: that would read as
 * extra memory in use. `zram` is snapshot.zram, or null while the first measurement is pending.
 * @param {{memUsedTotal: number, origDataSize: number}|null} zram
 * @param {"measuring"|"failed"|"ok"} state
 * @returns {{label: string, value: string, note: string}}
 */
function compressedMemoryView(zram, state, locale) {
  var label = tr("Compressed memory", undefined, locale);
  if (state === "failed") return { label: label, value: tr("Not available", undefined, locale), note: "" };
  if (!zram || state === "measuring") return { label: label, value: tr("Measuring…", undefined, locale), note: "" };
  if (!isFinite(Number(zram.memUsedTotal)) || Number(zram.memUsedTotal) < COMPRESSED_MEMORY_NEGLIGIBLE_BYTES) {
    return { label: label, value: tr("Not in use", undefined, locale), note: "" };
  }
  return {
    label: label,
    value: tr("%s of RAM", [formatCompressedAmount(zram.memUsedTotal)], locale),
    note: tr("Holds %s of data from idle programs, squeezed to take less room. Already counted in Memory above, not extra.",
      [formatCompressedAmount(zram.origDataSize)], locale)
  };
}

/** Parses one `usage-snapshot.py --zram` answer into snapshot.zram, or null when it is unusable. */
function parseCompressedProbe(rawText) {
  var parsed = parseUsageSnapshot(rawText);
  return parsed.ok ? parsed.snapshot.zram : null;
}

// --- View state (section 6) ---

/**
 * @param {{hasSnapshot: boolean, hasFailure: boolean, programCount: number, measuring: boolean,
 *   paused: boolean, ageMs: number}} s ageMs = age of the last good snapshot
 * @returns {"loading"|"measuring"|"live"|"paused"|"empty"|"error"|"stale"}
 */
function usageViewState(s) {
  if (!s.hasSnapshot) return s.hasFailure ? "error" : "loading";
  if (s.hasFailure && s.ageMs > USAGE_STALE_AFTER_MS) return "stale";
  if (s.programCount === 0) return "empty";
  if (s.paused) return "paused";
  if (s.measuring) return "measuring";
  return "live";
}

/** Whole seconds up to 2 minutes, then minutes: "14 s", "3 min". */
function usageAgeText(ageMs) {
  var s = Math.max(0, Math.round(Number(ageMs) / 1000));
  return s < 120 ? tr("%d s", [s]) : tr("%d min", [Math.round(s / 60)]);
}

/** Footer status line for a state. */
function usageFooterText(state, ageMs, frozen, locale) {
  if (state === "loading") return tr("Reading what is running…", undefined, locale);
  if (state === "measuring") return tr("Measuring CPU… numbers appear in a few seconds", undefined, locale);
  if (state === "paused") return tr("Paused", undefined, locale);
  if (frozen) return tr("Order paused while you point at the list", undefined, locale);
  if (Number(ageMs) < USAGE_JUST_NOW_MS) return tr("Updated just now", undefined, locale);
  return tr("Updated %s ago", [usageAgeText(ageMs)], locale);
}

/** Text of the amber banner above the table (stale state). */
function usageStaleText(ageMs, locale) {
  return tr("Showing data from %s ago. Couldn't refresh.", [usageAgeText(ageMs)], locale);
}

/**
 * Error copy: what happened in plain words, a next step is always offered by the view.
 * @param {"timeout"|"exit"|"invalid"} kind
 * @param {number} [exitCode]
 * @returns {{reason: string, technical: string}}
 */
function usageErrorInfo(kind, exitCode, locale) {
  if (kind === "timeout") {
    return {
      reason: tr("The list could not be collected because the system took too long to answer.", undefined, locale),
      technical: tr("Technical detail: usage collector timed out after %d s.", [Math.round(USAGE_TIMEOUT_MS / 1000)], locale)
    };
  }
  if (kind === "exit") {
    return {
      reason: tr("The list of running programs could not be read.", undefined, locale),
      technical: tr("Technical detail: usage collector exited with code %d.", [Number(exitCode) || 0], locale)
    };
  }
  return {
    reason: tr("The system answered in a way that could not be understood.", undefined, locale),
    technical: tr("Technical detail: usage collector returned an unreadable answer.", undefined, locale)
  };
}

// --- Layout decisions (pure, so the rule is testable) ---

/**
 * Side by side (D4 = B) or replace in place (A). The usage card goes to the side of the Doctor card
 * that faces the middle of the screen (left of it for bottom, top and right bars; right of it for a
 * left bar), `gap` away. If it would leave the screen minus the edge inset on that side, fall back to
 * replacing the Doctor. Unknown geometry also falls back (the safe choice).
 * @param {{screenW:number, barPos:string, barThickness:number, inset:number, doctorX:number,
 *   doctorW:number, usageW:number, gap:number, anchorScreenX?:number}} g
 * @returns {{mode: "side"|"replace", x: number, gap: number, anchorLocalX: number}}
 *   x = left edge of the usage card; gap = bar distance for the card on a vertical bar;
 *   anchorLocalX = x of a zero-width anchor, inside the real anchor item, that centres the card on x.
 */
function usagePlacement(g) {
  var replace = { mode: "replace", x: 0, gap: 0, anchorLocalX: 0 };
  var screenW = Number(g.screenW), doctorW = Number(g.doctorW), usageW = Number(g.usageW);
  if (!(screenW > 0) || !(doctorW > 0) || !(usageW > 0) || !isFinite(Number(g.doctorX))) return replace;
  var inset = Math.max(0, Number(g.inset) || 0);
  var gap = Math.max(0, Number(g.gap) || 0);
  var toRight = g.barPos === "left";
  var x = toRight ? Number(g.doctorX) + doctorW + gap : Number(g.doctorX) - gap - usageW;
  if (x < inset || x + usageW > screenW - inset) return replace;
  var bar = Math.max(0, Number(g.barThickness) || 0);
  var vertical = g.barPos === "left" || g.barPos === "right";
  var barGap = 0;
  if (vertical) barGap = g.barPos === "left" ? x - bar : screenW - bar - usageW - x;
  return {
    mode: "side",
    x: x,
    gap: barGap,
    anchorLocalX: x + usageW / 2 - (Number(g.anchorScreenX) || 0)
  };
}

/**
 * The summary compacts (legend, compressed-memory sentence and footer note hidden) when the full
 * version would leave the list less than its floor (heading + USAGE_LIST_MIN_ROWS rows).
 * @param {number} capHeight card height cap (Model.cardMaxHeight); 0 = unknown, never compact
 * @param {number} fixedFullHeight everything but heading and list, with the full summary
 */
function usageNeedsCompactSummary(capHeight, fixedFullHeight) {
  var cap = Number(capHeight);
  if (!(cap > 0)) return false;
  var floor = USAGE_HEADING_HEIGHT + USAGE_LIST_MIN_ROWS * USAGE_ROW_HEIGHT;
  return Number(fixedFullHeight) + floor > cap;
}

// --- Process termination (pure validation, argv, parsing and state machine) ---

function usageGroupTargetId(groupKey) {
  return "group:" + String(groupKey || "");
}

function usageProcessTargetId(pid, startTicks) {
  return "proc:" + Number(pid) + ":" + Number(startTicks || 0);
}

/** Targets list [{pid, startTicks, exe, comm}] for an entire program group. */
// Normalise JS Arrays and QML signal/property sequences (V4Sequence / QVariantList) into plain Arrays.
function _toArray(val) {
  if (!val) return [];
  if (Array.isArray(val)) return val.slice();
  if (typeof val !== "string" && typeof val.length === "number") {
    var out = [];
    for (var i = 0; i < val.length; i++) out.push(val[i]);
    return out;
  }
  return [];
}

function _protectedSets(context) {
  var ctx = context || {};
  var protExes = Array.isArray(ctx.protectedExes) ? ctx.protectedExes : USAGE_PROTECTED_EXES;
  var protComms = Array.isArray(ctx.protectedComms) ? ctx.protectedComms : USAGE_PROTECTED_COMMS;
  var protUnits = Array.isArray(ctx.protectedUnitPrefixes) ? ctx.protectedUnitPrefixes : USAGE_PROTECTED_UNIT_PREFIXES;
  var exeSet = {};
  var commSet = {};
  protExes.forEach(function(e) { exeSet[String(e).toLowerCase()] = true; });
  protComms.forEach(function(c) { commSet[String(c).toLowerCase()] = true; });
  return { exeSet: exeSet, commSet: commSet, unitPrefixes: protUnits.map(function(u) { return String(u).toLowerCase(); }) };
}

function isValidUsageServiceUnit(unit) {
  if (typeof unit !== "string" || !unit) return false;
  if (!USAGE_SERVICE_UNIT_REGEX.test(unit)) return false;
  if (/^user@\d+\.service$/.test(unit)) return false;
  return true;
}

function isUsageUnitProtected(unit, context) {
  if (!unit) return false;
  var sets = _protectedSets(context);
  var low = String(unit).toLowerCase();
  var base = low.slice(-8) === ".service" ? low.slice(0, -8) : low;
  if (sets.exeSet[base] || sets.commSet[base]) return true;
  return sets.unitPrefixes.some(function(p) {
    return base === p || base.indexOf(p + "-") === 0 || base.indexOf(p + "@") === 0 || base.indexOf(p + ".") === 0 || base.indexOf(p + "_") === 0;
  });
}

/** True when closing this process would end the desktop session or monitor itself. */
function isUsageProcessProtected(proc, context) {
  if (!proc) return false;
  if (Number(proc.pid) === 1) return true;
  var sets = _protectedSets(context);
  var rawExe = String(proc.exe || "").toLowerCase();
  var cleanExe = _cleanExe(proc.exe || "").toLowerCase();
  var comm = String(proc.comm || "").toLowerCase();
  return !!(
    (rawExe && sets.exeSet[rawExe]) ||
    (cleanExe && sets.exeSet[cleanExe]) ||
    (comm && sets.commSet[comm]) ||
    (proc.unit && isUsageUnitProtected(proc.unit, context))
  );
}

/** True when a program group belongs to the protected session/monitor list. */
function isUsageProgramProtected(program, context) {
  if (!program) return false;
  if (isUsageProcessProtected({ exe: program.exe || program.key || "", comm: "" }, context)) return true;
  var procs = _toArray(program.processes);
  if (procs.length > 0) {
    return procs.some(function(p) { return isUsageProcessProtected(p, context); });
  }
  return false;
}

function usageTargetsForProgram(program) {
  if (!program) return [];
  var procs = _toArray(program.processes);
  if (procs.length === 0) return [];
  return procs.map(function(p) {
    return {
      pid: Number(p.pid),
      startTicks: Number(p.startTicks || 0),
      exe: String(p.exe || program.exe || ""),
      comm: String(p.comm || ""),
      unit: String(p.unit || "")
    };
  });
}

/**
 * CLI arguments for scripts/usage-terminate.py. Returns [] when there are no valid targets.
 * @param {Array<{pid:number,startTicks:number}>} targets
 * @param {string} [signalName]
 * @param {{dryRun?:boolean, waitMs?:number, excludePids?:number[]}} [options]
 */
function usageTerminateArgv(targets, signalName, options) {
  var targetList = _toArray(targets);
  if (targetList.length === 0) return [];
  var opts = options || {};
  var sig = String(signalName || USAGE_TERMINATE_SIGNAL_TERM).toUpperCase();
  if (sig !== USAGE_TERMINATE_SIGNAL_TERM && sig !== USAGE_TERMINATE_SIGNAL_KILL) {
    sig = USAGE_TERMINATE_SIGNAL_TERM;
  }
  var argv = ["--signal", sig];
  if (opts.waitMs !== undefined && opts.waitMs !== null && isFinite(Number(opts.waitMs))) {
    argv.push("--wait-ms", String(Math.max(0, Math.round(Number(opts.waitMs)))));
  } else if (!opts.dryRun) {
    argv.push("--wait-ms", String(sig === USAGE_TERMINATE_SIGNAL_KILL ? 500 : USAGE_TERMINATE_WAIT_MS));
  }
  if (opts.dryRun) argv.push("--dry-run");
  _toArray(opts.excludePids).forEach(function(ep) {
    var n = Number(ep);
    if (isFinite(n) && n > 0 && Math.floor(n) === n) argv.push("--exclude-pid", String(n));
  });
  var seen = {};
  var count = 0;
  targetList.forEach(function(t) {
    if (!t) return;
    var pid = Number(t.pid);
    var ticks = Number(t.startTicks);
    if (!isFinite(pid) || !isFinite(ticks) || pid <= 0 || ticks <= 0) return;
    if (Math.floor(pid) !== pid || Math.floor(ticks) !== ticks) return;
    if (seen[pid]) return;
    seen[pid] = true;
    argv.push("--target", pid + ":" + ticks);
    count += 1;
  });
  return count > 0 ? argv : [];
}

function usageStopServiceCommandHint(units) {
  var valid = [];
  var seen = {};
  _toArray(units).forEach(function(u) {
    if (isValidUsageServiceUnit(u) && !seen[u]) {
      seen[u] = true;
      valid.push(u);
    }
  });
  if (valid.length === 0) return "";
  return USAGE_SERVICE_CMD + " " + USAGE_SERVICE_SCOPE_FLAG + " " + USAGE_SERVICE_START_VERB + " " + valid.join(" ");
}

/**
 * CLI arguments for scripts/usage-terminate.py --stop-unit mode.
 * Only permits units present in the validated targets' cgroup `unit` fields.
 */
function usageStopServiceArgv(targets, units, options) {
  var targetList = _toArray(targets);
  if (targetList.length === 0) return [];
  var opts = options || {};
  var derived = {};
  var pidArgs = [];
  var seenPid = {};
  targetList.forEach(function(t) {
    if (!t) return;
    var pid = Number(t.pid);
    var ticks = Number(t.startTicks);
    if (!isFinite(pid) || !isFinite(ticks) || pid <= 0 || ticks <= 0) return;
    if (Math.floor(pid) !== pid || Math.floor(ticks) !== ticks) return;
    if (t.unit && isValidUsageServiceUnit(String(t.unit)) && !isUsageUnitProtected(String(t.unit))) {
      derived[String(t.unit)] = true;
    }
    if (!seenPid[pid]) {
      seenPid[pid] = true;
      pidArgs.push("--target", pid + ":" + ticks);
    }
  });
  if (pidArgs.length === 0) return [];

  var unitArgs = [];
  var seenUnit = {};
  _toArray(units).forEach(function(u) {
    var s = String(u || "");
    if (!isValidUsageServiceUnit(s) || isUsageUnitProtected(s) || !derived[s] || seenUnit[s]) return;
    seenUnit[s] = true;
    unitArgs.push("--stop-unit", s);
  });
  if (unitArgs.length === 0) return [];

  var argv = unitArgs.slice();
  if (opts.noWait) argv.push("--no-wait");
  if (opts.waitMs !== undefined && opts.waitMs !== null && isFinite(Number(opts.waitMs))) {
    argv.push("--wait-ms", String(Math.max(0, Math.round(Number(opts.waitMs)))));
  }
  if (opts.dryRun) argv.push("--dry-run");
  _toArray(opts.excludePids).forEach(function(ep) {
    var n = Number(ep);
    if (isFinite(n) && n > 0 && Math.floor(n) === n) argv.push("--exclude-pid", String(n));
  });
  return argv.concat(pidArgs);
}

function _validatedUnitArgs(flag, units, options) {
  var argv = [];
  var seen = {};
  _toArray(units).forEach(function(u) {
    var s = String(u || "");
    if (!isValidUsageServiceUnit(s) || isUsageUnitProtected(s) || seen[s]) return;
    seen[s] = true;
    argv.push(flag, s);
  });
  if (argv.length === 0) return [];
  var opts = options || {};
  if (opts.waitMs !== undefined && opts.waitMs !== null && isFinite(Number(opts.waitMs))) {
    argv.push("--wait-ms", String(Math.max(0, Math.round(Number(opts.waitMs)))));
  }
  if (opts.dryRun) argv.push("--dry-run");
  return argv;
}

/** CLI arguments for scripts/usage-terminate.py --check-unit mode (read-only). */
function usageCheckUnitArgv(units) {
  return _validatedUnitArgs("--check-unit", units);
}

/** CLI arguments for scripts/usage-terminate.py --start-unit mode. */
function usageStartServiceArgv(units, options) {
  return _validatedUnitArgs("--start-unit", units, options);
}

/**
 * Pure validation mirroring scripts/usage-terminate.py so all safety rules are testable in Node.
 * @param {Array<{pid:number,startTicks:number,exe?:string,comm?:string}>} targets
 * @param {object} liveByPid map of pid -> {pid, startTicks, uid?, exe?, comm?}
 * @param {{actorUid?:number,selfPid?:number,snapshotPid?:number,protectedExes?:string[],protectedComms?:string[]}} [context]
 * @returns {{valid: Array<{pid:number,startTicks:number}>, skipped: Array<{pid:number,reason:string}>}}
 */
function validateTerminateTargets(targets, liveByPid, context) {
  var list = Array.isArray(targets) ? targets : [];
  var liveMap = liveByPid || {};
  var ctx = context || {};
  var sets = _protectedSets(ctx);
  var protExeSet = sets.exeSet;
  var protCommSet = sets.commSet;

  var valid = [];
  var skipped = [];
  var seen = {};

  list.forEach(function(t) {
    var pid = t && t.pid !== undefined ? Number(t.pid) : 0;
    var ticks = t && t.startTicks !== undefined ? Number(t.startTicks) : 0;
    if (!isFinite(pid) || !isFinite(ticks) || pid <= 0 || ticks <= 0 || Math.floor(pid) !== pid || Math.floor(ticks) !== ticks) {
      skipped.push({ pid: isFinite(pid) ? pid : 0, reason: "invalid_target" });
      return;
    }
    if (seen[pid]) {
      skipped.push({ pid: pid, reason: "duplicate" });
      return;
    }
    seen[pid] = true;
    if (pid === 1) {
      skipped.push({ pid: pid, reason: "pid_1" });
      return;
    }
    if ((ctx.selfPid && pid === Number(ctx.selfPid)) || (ctx.snapshotPid && pid === Number(ctx.snapshotPid))) {
      skipped.push({ pid: pid, reason: "self_pid" });
      return;
    }
    var live = liveMap[pid] || liveMap[String(pid)] || null;
    if (!live) {
      skipped.push({ pid: pid, reason: "not_found" });
      return;
    }
    if (live.uid !== undefined && live.uid !== null) {
      var uid = Number(live.uid);
      if (uid === 0) {
        skipped.push({ pid: pid, reason: "root_process" });
        return;
      }
      if (ctx.actorUid !== undefined && ctx.actorUid !== null && uid !== Number(ctx.actorUid)) {
        skipped.push({ pid: pid, reason: "different_uid" });
        return;
      }
    }
    if (Number(live.startTicks) !== ticks) {
      skipped.push({ pid: pid, reason: "pid_reused" });
      return;
    }
    var exe = String(live.exe !== undefined ? live.exe : (t.exe || "")).toLowerCase();
    var comm = String(live.comm !== undefined ? live.comm : (t.comm || "")).toLowerCase();
    if ((exe && protExeSet[exe]) || (comm && protCommSet[comm])) {
      skipped.push({ pid: pid, reason: "protected" });
      return;
    }
    valid.push({ pid: pid, startTicks: ticks });
  });

  return { valid: valid, skipped: skipped };
}

/** Parses one helper JSON response. Never throws. */
function parseUsageTerminateResult(exitCode, rawText) {
  if (Number(exitCode) !== 0) {
    return { ok: false, kind: "exit", exitCode: Number(exitCode) || 1 };
  }
  var data;
  try {
    data = JSON.parse(String(rawText === undefined || rawText === null ? "" : rawText));
  } catch (e) {
    return { ok: false, kind: "invalid", exitCode: 0 };
  }
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    return { ok: false, kind: "invalid", exitCode: 0 };
  }
  if (!Array.isArray(data.signalled) || !Array.isArray(data.skipped) || !Array.isArray(data.alive_after)) {
    return { ok: false, kind: "invalid", exitCode: 0 };
  }
  var units = {};
  if (data.units && typeof data.units === "object" && !Array.isArray(data.units)) {
    Object.keys(data.units).forEach(function(k) {
      var u = String(data.units[k] || "");
      if (u) units[String(k)] = u;
    });
  }
  var stoppedUnits = Array.isArray(data.stopped_units)
    ? data.stopped_units.map(String).filter(isValidUsageServiceUnit)
    : [];
  var stoppingUnits = Array.isArray(data.stopping_units)
    ? data.stopping_units.map(function(s) {
      if (typeof s === "string") return { unit: s, state: "deactivating", subState: "" };
      if (s && typeof s === "object") {
        return {
          unit: String(s.unit || ""),
          state: String(s.state || "deactivating"),
          subState: String(s.sub_state || "")
        };
      }
      return null;
    }).filter(function(s) { return s && isValidUsageServiceUnit(s.unit); })
    : [];
  var startedUnits = Array.isArray(data.started_units)
    ? data.started_units.map(String).filter(isValidUsageServiceUnit)
    : [];
  var failedUnits = Array.isArray(data.failed_units)
    ? data.failed_units.filter(function(f) { return f && typeof f === "object"; }).map(function(f) {
      return {
        unit: String(f.unit || ""),
        reason: String(f.reason || ""),
        state: String(f.state || ""),
        subState: String(f.sub_state || ""),
        result: String(f.result || ""),
        exitStatus: String(f.exit_status || "")
      };
    })
    : [];
  var rawTimeout = Number(data.stop_timeout_ms);
  var stopTimeoutMs = isFinite(rawTimeout) && rawTimeout > 0
    ? Math.min(USAGE_STOP_SERVICE_MAX_TIMEOUT_MS, Math.round(rawTimeout))
    : 0;
  return {
    ok: true,
    signalled: data.signalled.map(Number).filter(isFinite),
    skipped: data.skipped.filter(function(s) { return s && typeof s === "object"; }).map(function(s) {
      return { pid: Number(s.pid) || 0, reason: String(s.reason || "") };
    }),
    aliveAfter: data.alive_after.map(Number).filter(isFinite),
    units: units,
    stoppedUnits: stoppedUnits,
    stoppingUnits: stoppingUnits,
    startedUnits: startedUnits,
    failedUnits: failedUnits,
    stopTimeoutMs: stopTimeoutMs
  };
}

function usageTerminateSkipReasonText(reason, locale) {
  if (reason === "different_uid") return tr("Owned by another user", undefined, locale);
  if (reason === "root_process" || reason === "pid_1") return tr("System process cannot be closed", undefined, locale);
  if (reason === "self_pid") return tr("Could not close", undefined, locale);
  if (reason === "permission_denied") return tr("Permission denied", undefined, locale);
  if (reason === "protected") return tr("Protected: closing this would end your desktop session.", undefined, locale);
  if (reason === "not_found" || reason === "pid_reused") return tr("Process already stopped", undefined, locale);
  if (reason === "timed_out") return tr("Timed out", undefined, locale);
  return tr("Could not close", undefined, locale);
}

function _formatUnitFailDetail(failure) {
  if (!failure || typeof failure !== "object") return "";
  var st = String(failure.state || "");
  var res = String(failure.result || "");
  var code = String(failure.exitStatus || "");
  if (res === "exit-code" && code) return (st ? st + ": " : "") + "exit " + code;
  if (res && res !== "success") return (st ? st + ": " : "") + res;
  return st;
}

function usageStopServiceErrorText(failureOrReason, locale) {
  var f = typeof failureOrReason === "object" && failureOrReason ? failureOrReason : { reason: String(failureOrReason || "") };
  var reason = f.reason || "";
  if (reason === "permission_denied") return tr("Permission denied", undefined, locale);
  if (reason === "protected") return tr("Protected: closing this would end your desktop session.", undefined, locale);
  if (reason === "timed_out") {
    return f.state ? tr("Timed out (%s)", [f.state], locale) : tr("Timed out", undefined, locale);
  }
  var detail = _formatUnitFailDetail(f);
  if (detail) return tr("Could not stop service (%s)", [detail], locale);
  return tr("Could not stop service", undefined, locale);
}

function usageStartServiceErrorText(failureOrReason, locale) {
  var f = typeof failureOrReason === "object" && failureOrReason ? failureOrReason : { reason: String(failureOrReason || "") };
  var reason = f.reason || "";
  if (reason === "permission_denied") return tr("Permission denied", undefined, locale);
  if (reason === "protected") return tr("Protected: closing this would end your desktop session.", undefined, locale);
  if (reason === "timed_out") return tr("Timed out", undefined, locale);
  return tr("Could not start service", undefined, locale);
}

function usageTerminateInitialState() {
  return { entries: {} };
}

function _cloneEntries(entries) {
  var copy = {};
  Object.keys(entries || {}).forEach(function(k) {
    var e = entries[k];
    if (e) {
      copy[k] = Object.assign({}, e, {
        targets: Array.isArray(e.targets) ? e.targets.slice() : [],
        units: Array.isArray(e.units) ? e.units.slice() : [],
        actionUnits: Array.isArray(e.actionUnits) ? e.actionUnits.slice() : [],
        stoppedUnits: Array.isArray(e.stoppedUnits) ? e.stoppedUnits.slice() : [],
        stoppingUnits: Array.isArray(e.stoppingUnits) ? e.stoppingUnits.slice() : [],
        startedUnits: Array.isArray(e.startedUnits) ? e.startedUnits.slice() : [],
        unitStates: e.unitStates && typeof e.unitStates === "object" ? Object.assign({}, e.unitStates) : {},
        knownPids: Array.isArray(e.knownPids) ? e.knownPids.slice() : [],
        restartedUnits: Array.isArray(e.restartedUnits) ? e.restartedUnits.slice() : []
      });
    }
  });
  return copy;
}

function _cancelConfirmsIn(entries, keepId) {
  Object.keys(entries).forEach(function(k) {
    if (k === keepId) return;
    if (entries[k].phase === "confirm" || entries[k].phase === "stopConfirm" || entries[k].phase === "startConfirm") {
      delete entries[k];
    } else if (entries[k].phase === "forceConfirm") {
      entries[k].phase = "forcePrompt";
      entries[k].signal = USAGE_TERMINATE_SIGNAL_KILL;
      entries[k].expiresAt = 0;
    }
  });
}

function _goneReason(reason) {
  return reason === "not_found" || reason === "pid_reused";
}

function _collectUnits(targets, unitsMap, extraUnits) {
  var seen = {};
  var out = [];
  function add(u) {
    var s = String(u || "");
    if (s && !seen[s]) {
      seen[s] = true;
      out.push(s);
    }
  }
  _toArray(targets).forEach(function(t) { if (t && t.unit) add(t.unit); });
  if (unitsMap && typeof unitsMap === "object") {
    Object.keys(unitsMap).forEach(function(k) { add(unitsMap[k]); });
  }
  _toArray(extraUnits).forEach(add);
  out.sort();
  return out;
}

function _collectKnownPids(targets, groupPids) {
  var seen = {};
  var out = [];
  function add(p) {
    var n = Number(p);
    if (isFinite(n) && n > 0 && !seen[n]) {
      seen[n] = true;
      out.push(n);
    }
  }
  _toArray(targets).forEach(function(t) { if (t) add(t.pid); });
  _toArray(groupPids).forEach(add);
  return out;
}

function _groupKeyFor(targetId, ev) {
  if (ev && ev.groupKey) return String(ev.groupKey);
  var tid = String(targetId || "");
  if (tid.indexOf("group:") === 0) return tid.slice("group:".length);
  return "";
}

function _stoppableUnits(units) {
  return _toArray(units).filter(function(u) {
    return isValidUsageServiceUnit(u) && !isUsageUnitProtected(u);
  });
}

function _mergeUnitLists(a, b) {
  var out = [];
  var seen = {};
  _toArray(a).concat(_toArray(b)).forEach(function(u) {
    var s = String(u || "");
    if (s && !seen[s]) {
      seen[s] = true;
      out.push(s);
    }
  });
  return out;
}

/**
 * Pure state machine for process/group termination and user service stopping/starting:
 *   idle -> confirm -> closing -> (done | forcePrompt | error)
 *   confirm -> (STOP_SERVICE) -> stopConfirm -> stopping -> (done | error)
 *   done (stopService) -> (START_SERVICE) -> startConfirm -> starting -> (done | error)
 *   forcePrompt -> forceConfirm -> closing -> (done | error)
 * Confirmation expires after USAGE_TERMINATE_CONFIRM_MS or cancels on CANCEL (Esc / click outside).
 */
function usageTerminateTransition(state, event, nowMs) {
  var st = state && state.entries ? state : usageTerminateInitialState();
  var ev = event || {};
  var now = (nowMs !== undefined && nowMs !== null) ? Number(nowMs) : 0;
  var entries = _cloneEntries(st.entries);
  var effect = null;
  var tid = ev.targetId ? String(ev.targetId) : "";
  var cur = tid ? (entries[tid] || null) : null;

  if (ev.type === "PRESS" && tid) {
    var evTargets = _toArray(ev.targets);
    var targets = evTargets.length > 0 ? evTargets : (cur ? cur.targets : []);
    if (!cur || cur.phase === "idle") {
      if (targets.length === 0) return { state: { entries: entries }, effect: null };
      if (ev.isProtected || targets.every(function(t) { return isUsageProcessProtected(t); })) {
        _cancelConfirmsIn(entries, tid);
        entries[tid] = {
          targetId: tid,
          targetName: ev.targetName ? String(ev.targetName) : "",
          groupKey: _groupKeyFor(tid, ev),
          phase: "error",
          action: "terminate",
          signal: USAGE_TERMINATE_SIGNAL_TERM,
          targets: [],
          count: targets.length,
          closedCount: 0,
          memoryBytes: Number(ev.memoryBytes) || 0,
          estimated: !!ev.estimated,
          units: _collectUnits(targets, null, ev.units),
          actionUnits: [],
          stoppedUnits: [],
          stoppingUnits: [],
          startedUnits: [],
          unitStates: {},
          knownPids: _collectKnownPids(targets, ev.groupPids),
          restartedUnits: [],
          stopStartedAt: 0,
          stopDeadlineAt: 0,
          stopTimeoutSet: false,
          expiresAt: 0,
          doneAt: 0,
          errorText: tr("Protected: closing this would end your desktop session.", undefined, ev.locale)
        };
        return { state: { entries: entries }, effect: null };
      }
      _cancelConfirmsIn(entries, tid);
      entries[tid] = {
        targetId: tid,
        targetName: ev.targetName ? String(ev.targetName) : "",
        groupKey: _groupKeyFor(tid, ev),
        phase: "confirm",
        action: "terminate",
        signal: USAGE_TERMINATE_SIGNAL_TERM,
        targets: targets,
        count: targets.length,
        closedCount: 0,
        memoryBytes: Number(ev.memoryBytes) || 0,
        estimated: !!ev.estimated,
        units: _collectUnits(targets, null, ev.units),
        actionUnits: [],
        stoppedUnits: [],
        stoppingUnits: [],
        startedUnits: [],
        unitStates: {},
        knownPids: _collectKnownPids(targets, ev.groupPids),
        restartedUnits: [],
        stopStartedAt: 0,
        stopDeadlineAt: 0,
        stopTimeoutSet: false,
        expiresAt: now + USAGE_TERMINATE_CONFIRM_MS,
        doneAt: 0,
        errorText: ""
      };
    } else if (cur.phase === "confirm") {
      cur.phase = "closing";
      cur.action = "terminate";
      cur.expiresAt = 0;
      cur.errorText = "";
      effect = { type: "RUN", targetId: tid, signal: cur.signal, targets: cur.targets.slice() };
    } else if (cur.phase === "stopConfirm") {
      var runUnits = _stoppableUnits(cur.actionUnits && cur.actionUnits.length > 0 ? cur.actionUnits : cur.units);
      if (runUnits.length === 0) {
        delete entries[tid];
        return { state: { entries: entries }, effect: null };
      }
      cur.phase = "stopping";
      cur.action = "stopService";
      cur.actionUnits = runUnits;
      cur.stoppedUnits = [];
      cur.stoppingUnits = runUnits.slice();
      cur.unitStates = {};
      cur.stopStartedAt = now;
      cur.stopDeadlineAt = now + USAGE_STOP_SERVICE_MAX_TIMEOUT_MS;
      cur.stopTimeoutSet = false;
      cur.expiresAt = 0;
      cur.errorText = "";
      effect = { type: "RUN_STOP_UNIT", targetId: tid, units: runUnits.slice(), targets: cur.targets.slice() };
    } else if (cur.phase === "startConfirm") {
      var startUnits = _stoppableUnits(cur.actionUnits && cur.actionUnits.length > 0 ? cur.actionUnits : cur.stoppedUnits);
      if (startUnits.length === 0) {
        delete entries[tid];
        return { state: { entries: entries }, effect: null };
      }
      cur.phase = "starting";
      cur.action = "startService";
      cur.actionUnits = startUnits;
      cur.startedUnits = [];
      cur.expiresAt = 0;
      cur.errorText = "";
      effect = { type: "RUN_START_UNIT", targetId: tid, units: startUnits.slice() };
    } else if (cur.phase === "forcePrompt") {
      _cancelConfirmsIn(entries, tid);
      cur.phase = "forceConfirm";
      cur.action = "terminate";
      cur.signal = USAGE_TERMINATE_SIGNAL_KILL;
      cur.expiresAt = now + USAGE_TERMINATE_CONFIRM_MS;
      cur.errorText = "";
    } else if (cur.phase === "forceConfirm") {
      cur.phase = "closing";
      cur.action = "terminate";
      cur.expiresAt = 0;
      cur.errorText = "";
      effect = { type: "RUN", targetId: tid, signal: cur.signal, targets: cur.targets.slice() };
    } else if (cur.phase === "error") {
      if (cur.action === "startService") {
        var retryStartUnits = _stoppableUnits(cur.actionUnits && cur.actionUnits.length > 0 ? cur.actionUnits : cur.stoppedUnits);
        if (retryStartUnits.length === 0) {
          delete entries[tid];
          return { state: { entries: entries }, effect: null };
        }
        cur.phase = "starting";
        cur.startedUnits = [];
        cur.expiresAt = 0;
        cur.errorText = "";
        effect = { type: "RUN_START_UNIT", targetId: tid, units: retryStartUnits.slice() };
      } else if (cur.action === "stopService") {
        var retryUnits = _stoppableUnits(cur.actionUnits && cur.actionUnits.length > 0 ? cur.actionUnits : cur.units);
        if (retryUnits.length === 0 || cur.targets.length === 0) {
          delete entries[tid];
          return { state: { entries: entries }, effect: null };
        }
        cur.phase = "stopping";
        cur.stoppedUnits = [];
        cur.stoppingUnits = retryUnits.slice();
        cur.unitStates = {};
        cur.stopStartedAt = now;
        cur.stopDeadlineAt = now + USAGE_STOP_SERVICE_MAX_TIMEOUT_MS;
        cur.stopTimeoutSet = false;
        cur.expiresAt = 0;
        cur.errorText = "";
        effect = { type: "RUN_STOP_UNIT", targetId: tid, units: retryUnits.slice(), targets: cur.targets.slice() };
      } else {
        if (cur.targets.length === 0) {
          delete entries[tid];
          return { state: { entries: entries }, effect: null };
        }
        cur.phase = "closing";
        cur.expiresAt = 0;
        cur.errorText = "";
        effect = { type: "RUN", targetId: tid, signal: cur.signal, targets: cur.targets.slice() };
      }
    }
  } else if (ev.type === "STOP_SERVICE" && tid && cur && cur.phase === "confirm") {
    var stoppable = _stoppableUnits(_collectUnits(cur.targets, null, cur.units));
    if (stoppable.length > 0) {
      _cancelConfirmsIn(entries, tid);
      cur.phase = "stopConfirm";
      cur.action = "stopService";
      cur.actionUnits = stoppable;
      cur.expiresAt = now + USAGE_TERMINATE_CONFIRM_MS;
      cur.errorText = "";
    }
  } else if (ev.type === "START_SERVICE" && tid && cur && cur.phase === "done" && cur.action === "stopService") {
    var startable = _stoppableUnits(cur.stoppedUnits);
    if (startable.length > 0) {
      _cancelConfirmsIn(entries, tid);
      cur.phase = "startConfirm";
      cur.action = "startService";
      cur.actionUnits = startable;
      cur.expiresAt = now + USAGE_TERMINATE_CONFIRM_MS;
      cur.errorText = "";
    }
  } else if (ev.type === "CANCEL") {
    if (tid) {
      if (cur) {
        if (cur.phase === "confirm" || cur.phase === "stopConfirm" || cur.phase === "startConfirm" || cur.phase === "error" || cur.phase === "done") delete entries[tid];
        else if (cur.phase === "forceConfirm") {
          cur.phase = "forcePrompt";
          cur.signal = USAGE_TERMINATE_SIGNAL_KILL;
          cur.expiresAt = 0;
        }
      }
    } else {
      _cancelConfirmsIn(entries, "");
    }
  } else if (ev.type === "TICK") {
    Object.keys(entries).forEach(function(k) {
      var e = entries[k];
      if ((e.phase === "confirm" || e.phase === "stopConfirm" || e.phase === "startConfirm") && now >= e.expiresAt) {
        delete entries[k];
      } else if (e.phase === "forceConfirm" && now >= e.expiresAt) {
        e.phase = "forcePrompt";
        e.signal = USAGE_TERMINATE_SIGNAL_KILL;
        e.expiresAt = 0;
      } else if (e.phase === "done" && now >= e.doneAt) {
        delete entries[k];
      }
    });
  } else if (ev.type === "FINISH" && cur && cur.phase === "stopping") {
    var stopParsed = parseUsageTerminateResult(ev.exitCode, ev.stdout);
    if (!stopParsed.ok) {
      cur.phase = "error";
      cur.stoppingUnits = [];
      cur.errorText = tr("Could not stop service", undefined, ev.locale);
    } else {
      cur.stoppedUnits = _mergeUnitLists(cur.stoppedUnits, stopParsed.stoppedUnits);
      var stateMap = Object.assign({}, cur.unitStates || {});
      stopParsed.stoppingUnits.forEach(function(s) { stateMap[s.unit] = s.state || "deactivating"; });
      cur.unitStates = stateMap;
      if (stopParsed.stopTimeoutMs > 0 && !cur.stopTimeoutSet) {
        var baseStart = cur.stopStartedAt > 0 ? cur.stopStartedAt : now;
        cur.stopDeadlineAt = baseStart + Math.min(USAGE_STOP_SERVICE_MAX_TIMEOUT_MS, stopParsed.stopTimeoutMs);
        cur.stopTimeoutSet = true;
      }
      if (stopParsed.failedUnits.length > 0) {
        cur.phase = "error";
        cur.stoppingUnits = [];
        cur.errorText = usageStopServiceErrorText(stopParsed.failedUnits[0], ev.locale);
      } else if (stopParsed.stoppingUnits.length > 0) {
        var stillStopping = stopParsed.stoppingUnits.map(function(s) { return s.unit; });
        cur.stoppingUnits = stillStopping;
        if (cur.stopDeadlineAt > 0 && now >= cur.stopDeadlineAt) {
          var firstState = stateMap[stillStopping[0]] || "deactivating";
          cur.phase = "error";
          cur.stoppingUnits = [];
          cur.errorText = usageStopServiceErrorText({ reason: "timed_out", state: firstState }, ev.locale);
        } else {
          effect = {
            type: "POLL_STOP_UNIT",
            targetId: tid,
            units: stillStopping.slice(),
            intervalMs: USAGE_STOP_SERVICE_POLL_MS
          };
        }
      } else if (cur.stoppedUnits.length > 0) {
        cur.phase = "done";
        cur.action = "stopService";
        cur.stoppingUnits = [];
        cur.doneAt = now + USAGE_STOP_SERVICE_DONE_MS;
        cur.errorText = "";
        effect = { type: "REFRESH" };
      } else {
        cur.phase = "error";
        cur.stoppingUnits = [];
        cur.errorText = tr("Could not stop service", undefined, ev.locale);
      }
    }
  } else if (ev.type === "FINISH" && cur && cur.phase === "starting") {
    var startParsed = parseUsageTerminateResult(ev.exitCode, ev.stdout);
    if (!startParsed.ok) {
      cur.phase = "error";
      cur.action = "startService";
      cur.errorText = tr("Could not start service", undefined, ev.locale);
    } else if (startParsed.failedUnits.length > 0 || startParsed.startedUnits.length === 0) {
      var startFailure = startParsed.failedUnits.length > 0 ? startParsed.failedUnits[0] : {};
      cur.phase = "error";
      cur.action = "startService";
      cur.errorText = usageStartServiceErrorText(startFailure, ev.locale);
    } else {
      cur.phase = "done";
      cur.action = "startService";
      cur.startedUnits = startParsed.startedUnits.slice();
      cur.stoppedUnits = [];
      cur.doneAt = now + USAGE_TERMINATE_DONE_MS;
      cur.errorText = "";
      effect = { type: "REFRESH" };
    }
  } else if (ev.type === "FINISH" && cur && cur.phase === "closing") {
    var parsed = parseUsageTerminateResult(ev.exitCode, ev.stdout);
    if (!parsed.ok) {
      cur.phase = "error";
      cur.errorText = tr("Could not close", undefined, ev.locale);
    } else {
      cur.units = _collectUnits(cur.targets, parsed.units, cur.units);
      var closed = Math.max(0, parsed.signalled.length - parsed.aliveAfter.length);
      if (parsed.aliveAfter.length > 0) {
        var aliveSet = {};
        parsed.aliveAfter.forEach(function(p) { aliveSet[p] = true; });
        var surviving = cur.targets.filter(function(t) { return aliveSet[Number(t.pid)] === true; });
        if (surviving.length === 0) {
          surviving = parsed.aliveAfter.map(function(p) { return { pid: p, startTicks: 0 }; });
        }
        cur.targets = surviving;
        cur.count = surviving.length;
        cur.closedCount = closed;
        if (cur.signal === USAGE_TERMINATE_SIGNAL_TERM) {
          cur.phase = "forcePrompt";
          cur.signal = USAGE_TERMINATE_SIGNAL_KILL;
          cur.errorText = "";
          effect = { type: "REFRESH" };
        } else {
          cur.phase = "error";
          cur.errorText = trn(surviving.length, "%d still running", "%d still running", [surviving.length], ev.locale);
          effect = { type: "REFRESH" };
        }
      } else if (parsed.signalled.length === 0 && parsed.skipped.length > 0) {
        var blocking = parsed.skipped.filter(function(s) { return !_goneReason(s.reason); });
        if (blocking.length === 0) {
          cur.phase = "done";
          cur.closedCount = 0;
          cur.doneAt = now + USAGE_TERMINATE_DONE_MS;
          cur.errorText = "";
          effect = { type: "REFRESH" };
        } else {
          cur.phase = "error";
          cur.errorText = usageTerminateSkipReasonText(blocking[0].reason, ev.locale);
        }
      } else {
        cur.phase = "done";
        cur.closedCount = parsed.signalled.length;
        cur.doneAt = now + USAGE_TERMINATE_DONE_MS;
        cur.errorText = "";
        effect = { type: "REFRESH" };
      }
    }
  } else if (ev.type === "TIMEOUT" && cur && (cur.phase === "closing" || cur.phase === "stopping" || cur.phase === "starting")) {
    cur.phase = "error";
    cur.stoppingUnits = [];
    cur.errorText = tr("Timed out", undefined, ev.locale);
  } else if (ev.type === "DISMISS" && tid && cur && cur.phase !== "closing" && cur.phase !== "stopping" && cur.phase !== "starting") {
    delete entries[tid];
  } else if (ev.type === "PRUNE") {
    var present = {};
    (ev.presentIds || []).forEach(function(id) { present[String(id)] = true; });
    var progByKey = {};
    (Array.isArray(ev.programs) ? ev.programs : []).forEach(function(p) {
      if (p && p.key) progByKey[p.key] = p;
    });
    Object.keys(entries).forEach(function(k) {
      var e = entries[k];
      if (e.phase === "closing" || e.phase === "stopping" || e.phase === "starting" || e.phase === "startConfirm") return;
      if (e.phase === "error" && (e.action === "stopService" || e.action === "startService")) return;
      if (e.phase === "done") {
        // Keep finished feedback for its full window even if the target vanished from the list.
        if (now > 0 && now >= e.doneAt) {
          delete entries[k];
          return;
        }
        // Detect processes restarted by a systemd user service in the same group (new PID).
        if (e.action !== "stopService" && e.action !== "startService" && e.groupKey && progByKey[e.groupKey] && Array.isArray(progByKey[e.groupKey].processes)) {
          var known = {};
          (e.knownPids || []).forEach(function(pid) { known[Number(pid)] = true; });
          var newProcs = progByKey[e.groupKey].processes.filter(function(pr) {
            return !known[Number(pr.pid)] && (pr.unit || (e.units && e.units.length > 0));
          });
          if (newProcs.length > 0) {
            var newUnits = _collectUnits(newProcs, null, null);
            if (newUnits.length === 0) newUnits = e.units ? e.units.slice() : [];
            if (newUnits.length > 0) {
              e.restartedUnits = _collectUnits(null, null, (e.restartedUnits || []).concat(newUnits));
              e.doneAt = (now > 0 ? now : 0) + USAGE_TERMINATE_DONE_MS;
              newProcs.forEach(function(pr) {
                var pnum = Number(pr.pid);
                if (e.knownPids.indexOf(pnum) === -1) e.knownPids.push(pnum);
              });
            }
          }
        }
        return;
      }
      if (!present[k]) delete entries[k];
    });
  }

  return { state: { entries: entries }, effect: effect };
}

function usageTerminateHasConfirm(state) {
  var entries = (state && state.entries) || {};
  return Object.keys(entries).some(function(k) {
    var p = entries[k] && entries[k].phase;
    return p === "confirm" || p === "forceConfirm" || p === "stopConfirm" || p === "startConfirm";
  });
}

function usageTerminateIsBusy(state) {
  var entries = (state && state.entries) || {};
  return Object.keys(entries).some(function(k) {
    var p = entries[k] && entries[k].phase;
    return p === "confirm" || p === "forceConfirm" || p === "stopConfirm" || p === "startConfirm" || p === "closing" || p === "stopping" || p === "starting" || p === "forcePrompt" || p === "error";
  });
}

function usageTerminateEntry(state, targetId) {
  var entries = (state && state.entries) || {};
  return entries[String(targetId || "")] || null;
}

/**
 * Pure presentation properties for one group or process row's termination control.
 */
function usageTerminateDisplay(entry, count, memoryBytes, targetName, locale) {
  var phase = entry ? entry.phase : "idle";
  var n = entry && entry.count ? entry.count : Math.max(1, Number(count) || 1);
  var mem = entry && entry.memoryBytes !== undefined && phase !== "idle" ? entry.memoryBytes : (Number(memoryBytes) || 0);
  var memText = formatUsageBytes(mem, false);
  var name = String(targetName || (entry && entry.targetName) || "");
  var units = entry && Array.isArray(entry.units) ? entry.units : [];
  var stoppable = _stoppableUnits(units);
  var serviceText = units.length > 0 && (phase === "confirm" || phase === "forceConfirm")
    ? tr("Managed by %s; it may start again on its own.", [units.join(", ")], locale)
    : "";

  function spec(fields) {
    return Object.assign({
      phase: phase,
      buttonLabel: "",
      cancelVisible: false,
      cancelLabel: "",
      stopServiceVisible: false,
      stopServiceLabel: "",
      stopServiceAccessibleName: "",
      startServiceVisible: false,
      startServiceLabel: "",
      startServiceAccessibleName: "",
      statusText: "",
      serviceText: "",
      hintText: "",
      copyValue: "",
      copyLabel: "",
      copiedLabel: "",
      tone: "neutral",
      busy: false,
      accessibleName: ""
    }, fields);
  }

  if (phase === "confirm") {
    var cl = trn(n, "Confirm: closes %d process (%s)", "Confirm: closes %d processes (%s)", [n, memText], locale);
    var stopLabel = tr("Stop service", undefined, locale);
    return spec({
      buttonLabel: cl,
      cancelVisible: true,
      cancelLabel: tr("Cancel", undefined, locale),
      stopServiceVisible: stoppable.length > 0,
      stopServiceLabel: stopLabel,
      stopServiceAccessibleName: stoppable.length > 0 ? tr("Stop service %s", [stoppable.join(", ")], locale) : "",
      serviceText: serviceText,
      tone: "danger",
      accessibleName: cl
    });
  }
  if (phase === "stopConfirm") {
    var actionUnits = entry && Array.isArray(entry.actionUnits) && entry.actionUnits.length > 0 ? entry.actionUnits : stoppable;
    var unitNames = actionUnits.join(", ");
    var sl = tr("Confirm: stops %s until you start it again", [unitNames], locale);
    return spec({
      buttonLabel: sl,
      cancelVisible: true,
      cancelLabel: tr("Cancel", undefined, locale),
      tone: "danger",
      accessibleName: sl
    });
  }
  if (phase === "startConfirm") {
    var startActionUnits = entry && Array.isArray(entry.actionUnits) && entry.actionUnits.length > 0
      ? entry.actionUnits
      : _stoppableUnits(entry && entry.stoppedUnits);
    var startUnitNames = startActionUnits.join(", ");
    var startConfirmLabel = tr("Confirm: starts %s", [startUnitNames], locale);
    return spec({
      buttonLabel: startConfirmLabel,
      cancelVisible: true,
      cancelLabel: tr("Cancel", undefined, locale),
      tone: "neutral",
      accessibleName: startConfirmLabel
    });
  }
  if (phase === "closing") {
    var busyLabel = tr("Closing…", undefined, locale);
    return spec({
      buttonLabel: busyLabel,
      tone: "danger",
      busy: true,
      accessibleName: busyLabel
    });
  }
  if (phase === "stopping") {
    var stoppingList = entry && Array.isArray(entry.stoppingUnits) && entry.stoppingUnits.length > 0
      ? entry.stoppingUnits
      : (entry && Array.isArray(entry.actionUnits) ? entry.actionUnits : []);
    var stopBusyLabel = stoppingList.length > 0
      ? tr("Stopping %s…", [stoppingList.join(", ")], locale)
      : tr("Stopping…", undefined, locale);
    var partialStopped = entry && Array.isArray(entry.stoppedUnits) ? entry.stoppedUnits : [];
    return spec({
      buttonLabel: stopBusyLabel,
      hintText: partialStopped.length > 0 ? tr("Stopped %s", [partialStopped.join(", ")], locale) : "",
      tone: "neutral",
      busy: true,
      accessibleName: stopBusyLabel
    });
  }
  if (phase === "starting") {
    var startingList = entry && Array.isArray(entry.actionUnits) ? entry.actionUnits : [];
    var startBusyLabel = startingList.length > 0
      ? tr("Starting %s…", [startingList.join(", ")], locale)
      : tr("Starting…", undefined, locale);
    return spec({
      buttonLabel: startBusyLabel,
      tone: "neutral",
      busy: true,
      accessibleName: startBusyLabel
    });
  }
  if (phase === "forcePrompt") {
    var fq = tr("Force quit", undefined, locale);
    return spec({
      buttonLabel: fq,
      cancelVisible: true,
      cancelLabel: tr("Cancel", undefined, locale),
      statusText: trn(n, "%d still running", "%d still running", [n], locale),
      tone: "danger",
      accessibleName: name ? tr("Force quit %s", [name], locale) : fq
    });
  }
  if (phase === "forceConfirm") {
    var fl = trn(n, "Confirm: force-quits %d process (%s)", "Confirm: force-quits %d processes (%s)", [n, memText], locale);
    return spec({
      buttonLabel: fl,
      cancelVisible: true,
      cancelLabel: tr("Cancel", undefined, locale),
      serviceText: serviceText,
      tone: "danger",
      accessibleName: fl
    });
  }
  if (phase === "done") {
    var started = entry && Array.isArray(entry.startedUnits) ? entry.startedUnits : [];
    if (entry && entry.action === "startService" && started.length > 0) {
      var startedLabel = tr("Started %s", [started.join(", ")], locale);
      return spec({
        buttonLabel: startedLabel,
        accessibleName: startedLabel
      });
    }
    var stopped = entry && Array.isArray(entry.stoppedUnits) ? entry.stoppedUnits : [];
    if (stopped.length > 0) {
      var unitList = stopped.join(", ");
      var stoppedLabel = tr("Stopped %s", [unitList], locale);
      var cmdHint = usageStopServiceCommandHint(stopped);
      var startableUnits = _stoppableUnits(stopped);
      return spec({
        buttonLabel: stoppedLabel,
        startServiceVisible: startableUnits.length > 0,
        startServiceLabel: tr("Start again", undefined, locale),
        startServiceAccessibleName: startableUnits.length > 0 ? tr("Start again %s", [startableUnits.join(", ")], locale) : "",
        hintText: cmdHint ? tr("Start it again with: %s", [cmdHint], locale) : "",
        copyValue: cmdHint,
        copyLabel: tr("Copy", undefined, locale),
        copiedLabel: tr("Copied", undefined, locale),
        accessibleName: stoppedLabel
      });
    }
    var restarted = entry && Array.isArray(entry.restartedUnits) ? entry.restartedUnits : [];
    var closedCount = entry && entry.closedCount !== undefined ? Number(entry.closedCount) : 0;
    var dl = restarted.length > 0
      ? tr("Restarted by %s", [restarted.join(", ")], locale)
      : (closedCount > 0 ? tr("Closed %d", [closedCount], locale) : tr("Already stopped", undefined, locale));
    return spec({
      buttonLabel: dl,
      accessibleName: dl
    });
  }
  if (phase === "error") {
    var rl = tr("Try again", undefined, locale);
    var isUnitAction = entry && (entry.action === "stopService" || entry.action === "startService");
    var canRetry = !entry ? false : (isUnitAction ? (Array.isArray(entry.actionUnits) && entry.actionUnits.length > 0) : (Array.isArray(entry.targets) && entry.targets.length > 0));
    return spec({
      buttonLabel: canRetry ? rl : tr("Dismiss", undefined, locale),
      cancelVisible: canRetry,
      cancelLabel: tr("Cancel", undefined, locale),
      statusText: (entry && entry.errorText) ? entry.errorText : tr("Could not close", undefined, locale),
      tone: "danger",
      accessibleName: canRetry ? rl : tr("Dismiss", undefined, locale)
    });
  }
  var idleLabel = tr("Close", undefined, locale);
  return spec({
    phase: "idle",
    buttonLabel: idleLabel,
    accessibleName: name ? tr("Close %s", [name], locale) : idleLabel
  });
}

/**
 * Feedback entries (e.g. "Closed 3", "Stopping ...", "Stopped ..." / "Start again") whose row disappeared from the list after refresh.
 */
function usageTerminateOrphanDisplays(state, programsByKey, locale) {
  var entries = (state && state.entries) || {};
  var byKey = programsByKey || {};
  var out = [];
  Object.keys(entries).forEach(function(tid) {
    var e = entries[tid];
    if (!e || (e.phase !== "done" && e.phase !== "error" && e.phase !== "forcePrompt" && e.phase !== "stopping" && e.phase !== "startConfirm" && e.phase !== "starting")) return;
    var visible = false;
    if (tid.indexOf("group:") === 0) {
      var gk = tid.slice("group:".length);
      visible = !!byKey[gk];
    } else if (tid.indexOf("proc:") === 0) {
      var parts = tid.split(":");
      var pid = Number(parts[1]);
      var ticks = Number(parts[2] || 0);
      var prog = e.groupKey ? byKey[e.groupKey] : null;
      if (prog && Array.isArray(prog.processes)) {
        visible = prog.processes.some(function(pr) {
          return Number(pr.pid) === pid && Number(pr.startTicks || 0) === ticks;
        });
      }
    }
    if (!visible) {
      out.push({
        targetId: tid,
        targetName: e.targetName || e.groupKey || "",
        spec: usageTerminateDisplay(e, e.count, e.memoryBytes, e.targetName || e.groupKey || "", locale)
      });
    }
  });
  return out;
}

// Node.js module export compatibility (for testing without Qt)
if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    parseState: parseState,
    resolveStatus: resolveStatus,
    shouldShowBarWidget: shouldShowBarWidget,
    formatBytes: formatBytes,
    formatPercent: formatPercent,
    relativeTime: relativeTime,
    tooltipFor: tooltipFor,
    colorForStatus: colorForStatus,
    palette: palette,
    criticalLimits: criticalLimits,
    barTier: barTier,
    tierColor: tierColor,
    psiColor: psiColor,
    diskColor: diskColor,
    systemdStatusSummary: systemdStatusSummary,
    cardMaxHeight: cardMaxHeight,
    smartStatusSummary: smartStatusSummary,
    recentActionIcon: recentActionIcon,
    badgeInfo: badgeInfo,
    attentionFindings: attentionFindings,
    findingTier: findingTier,
    MAINTENANCE_IDS: MAINTENANCE_IDS,
    ACTION_LABELS: ACTION_LABELS,
    VIEW_ACTIONS: VIEW_ACTIONS,
    MEMORY_USERS_COMMAND: MEMORY_USERS_COMMAND,
    LOCAL_ICONS: LOCAL_ICONS,
    findingViewActionId: findingViewActionId,
    viewActionSpec: viewActionSpec,
    shellQuote: shellQuote,
    floatingTerminalCommand: floatingTerminalCommand,
    actionFailed: actionFailed,
    coredumpSummary: coredumpSummary,
    coredumpTip: coredumpTip,
    coredumpAttentionLines: coredumpAttentionLines,
    parseDismissResult: parseDismissResult,
    parseActionResult: parseActionResult,
    actionArgv: actionArgv,
    findingActionId: findingActionId,
    suggestionTip: suggestionTip,
    culpritLine: culpritLine,
    DISMISS_COREDUMPS_ARGV: DISMISS_COREDUMPS_ARGV,
    sectionStates: sectionStates,
    plainFindingText: plainFindingText,
    setI18n: setI18n,
    getI18n: getI18n,
    USAGE_SCHEMA_VERSION: USAGE_SCHEMA_VERSION,
    USAGE_REFRESH_MS: USAGE_REFRESH_MS,
    USAGE_TIMEOUT_MS: USAGE_TIMEOUT_MS,
    USAGE_SLOW_MS: USAGE_SLOW_MS,
    USAGE_PSS_EVERY: USAGE_PSS_EVERY,
    USAGE_DETAIL_PROCESS_LIMIT: USAGE_DETAIL_PROCESS_LIMIT,
    USAGE_STALE_AFTER_MS: USAGE_STALE_AFTER_MS,
    USAGE_PANEL_WIDTH: USAGE_PANEL_WIDTH,
    DOCTOR_PANEL_WIDTH: DOCTOR_PANEL_WIDTH,
    USAGE_SIDE_GAP: USAGE_SIDE_GAP,
    USAGE_ROW_HEIGHT: USAGE_ROW_HEIGHT,
    USAGE_HEADING_HEIGHT: USAGE_HEADING_HEIGHT,
    USAGE_LIST_MIN_ROWS: USAGE_LIST_MIN_ROWS,
    USAGE_MEMORY_COLUMN_WIDTH: USAGE_MEMORY_COLUMN_WIDTH,
    USAGE_CPU_COLUMN_WIDTH: USAGE_CPU_COLUMN_WIDTH,
    USAGE_ACTION_COLUMN_WIDTH: USAGE_ACTION_COLUMN_WIDTH,
    USAGE_PROC_MEMORY_COLUMN_WIDTH: USAGE_PROC_MEMORY_COLUMN_WIDTH,
    USAGE_PROC_CPU_COLUMN_WIDTH: USAGE_PROC_CPU_COLUMN_WIDTH,
    USAGE_PROC_ID_COLUMN_WIDTH: USAGE_PROC_ID_COLUMN_WIDTH,
    USAGE_PROC_COLUMN_GAP: USAGE_PROC_COLUMN_GAP,
    USAGE_HOVER_TIP_DELAY_MS: USAGE_HOVER_TIP_DELAY_MS,
    USAGE_SORT_KEYS: USAGE_SORT_KEYS,
    USAGE_DEFAULT_SORT: USAGE_DEFAULT_SORT,
    USAGE_TERMINATE_SCRIPT: USAGE_TERMINATE_SCRIPT,
    USAGE_TERMINATE_SIGNAL_TERM: USAGE_TERMINATE_SIGNAL_TERM,
    USAGE_TERMINATE_SIGNAL_KILL: USAGE_TERMINATE_SIGNAL_KILL,
    USAGE_TERMINATE_WAIT_MS: USAGE_TERMINATE_WAIT_MS,
    USAGE_TERMINATE_TIMEOUT_MS: USAGE_TERMINATE_TIMEOUT_MS,
    USAGE_TERMINATE_CONFIRM_MS: USAGE_TERMINATE_CONFIRM_MS,
    USAGE_TERMINATE_DONE_MS: USAGE_TERMINATE_DONE_MS,
    USAGE_PROTECTED_EXES: USAGE_PROTECTED_EXES,
    USAGE_PROTECTED_COMMS: USAGE_PROTECTED_COMMS,
    USAGE_PROTECTED_UNIT_PREFIXES: USAGE_PROTECTED_UNIT_PREFIXES,
    USAGE_SERVICE_CMD: USAGE_SERVICE_CMD,
    USAGE_SERVICE_SCOPE_FLAG: USAGE_SERVICE_SCOPE_FLAG,
    USAGE_SERVICE_STOP_VERB: USAGE_SERVICE_STOP_VERB,
    USAGE_SERVICE_START_VERB: USAGE_SERVICE_START_VERB,
    USAGE_SERVICE_SHOW_VERB: USAGE_SERVICE_SHOW_VERB,
    USAGE_SERVICE_UNIT_REGEX: USAGE_SERVICE_UNIT_REGEX,
    USAGE_STOP_SERVICE_POLL_MS: USAGE_STOP_SERVICE_POLL_MS,
    USAGE_STOP_SERVICE_MAX_TIMEOUT_MS: USAGE_STOP_SERVICE_MAX_TIMEOUT_MS,
    USAGE_STOP_SERVICE_DONE_MS: USAGE_STOP_SERVICE_DONE_MS,
    USAGE_START_SERVICE_TIMEOUT_MS: USAGE_START_SERVICE_TIMEOUT_MS,
    isValidUsageServiceUnit: isValidUsageServiceUnit,
    isUsageUnitProtected: isUsageUnitProtected,
    usageStopServiceCommandHint: usageStopServiceCommandHint,
    usageStopServiceArgv: usageStopServiceArgv,
    usageCheckUnitArgv: usageCheckUnitArgv,
    usageStartServiceArgv: usageStartServiceArgv,
    usageStopServiceErrorText: usageStopServiceErrorText,
    usageStartServiceErrorText: usageStartServiceErrorText,
    USAGE_APP_NAMES: USAGE_APP_NAMES,
    USAGE_ROLE_LABELS: USAGE_ROLE_LABELS,
    parseUsageSnapshot: parseUsageSnapshot,
    usageCollectorArgs: usageCollectorArgs,
    usageRunTooSlow: usageRunTooSlow,
    usageCollectorShouldRun: usageCollectorShouldRun,
    usageMayStartRun: usageMayStartRun,
    usageProgramKey: usageProgramKey,
    usageProgramName: usageProgramName,
    usageProcessLabel: usageProcessLabel,
    resolveUsageMemory: resolveUsageMemory,
    usageCpuShares: usageCpuShares,
    groupUsage: groupUsage,
    defaultSortDirection: defaultSortDirection,
    nextUsageSort: nextUsageSort,
    sortUsage: sortUsage,
    sortUsageProcesses: sortUsageProcesses,
    usageDetail: usageDetail,
    resolveUsageOrder: resolveUsageOrder,
    applyUsageOrder: applyUsageOrder,
    usageSummary: usageSummary,
    usageTier: usageTier,
    formatUsageBytes: formatUsageBytes,
    formatUsageGiB: formatUsageGiB,
    formatCompressedAmount: formatCompressedAmount,
    COMPRESSED_MEMORY_NEGLIGIBLE_BYTES: COMPRESSED_MEMORY_NEGLIGIBLE_BYTES,
    formatUsageCpu: formatUsageCpu,
    usageProcessCountText: usageProcessCountText,
    usageCpuSummaryText: usageCpuSummaryText,
    usageMemorySummaryText: usageMemorySummaryText,
    usageMemoryBarName: usageMemoryBarName,
    usageBarPercent: usageBarPercent,
    usageColumnMaxima: usageColumnMaxima,
    usageCompressedSentence: usageCompressedSentence,
    compressedMemoryView: compressedMemoryView,
    parseCompressedProbe: parseCompressedProbe,
    usageViewState: usageViewState,
    usageAgeText: usageAgeText,
    usageFooterText: usageFooterText,
    usageStaleText: usageStaleText,
    usageErrorInfo: usageErrorInfo,
    usagePlacement: usagePlacement,
    usageNeedsCompactSummary: usageNeedsCompactSummary,
    usageGroupTargetId: usageGroupTargetId,
    usageProcessTargetId: usageProcessTargetId,
    isUsageProcessProtected: isUsageProcessProtected,
    isUsageProgramProtected: isUsageProgramProtected,
    usageTargetsForProgram: usageTargetsForProgram,
    usageTerminateArgv: usageTerminateArgv,
    validateTerminateTargets: validateTerminateTargets,
    parseUsageTerminateResult: parseUsageTerminateResult,
    usageTerminateSkipReasonText: usageTerminateSkipReasonText,
    usageTerminateInitialState: usageTerminateInitialState,
    usageTerminateTransition: usageTerminateTransition,
    usageTerminateHasConfirm: usageTerminateHasConfirm,
    usageTerminateIsBusy: usageTerminateIsBusy,
    usageTerminateEntry: usageTerminateEntry,
    usageTerminateDisplay: usageTerminateDisplay,
    usageTerminateOrphanDisplays: usageTerminateOrphanDisplays
  };
}
