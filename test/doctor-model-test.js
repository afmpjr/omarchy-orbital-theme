// test/doctor-model-test.js
// Unit tests for DoctorModel.js and I18n.js using Node.js assert.
// Validates all scenarios and edge cases from Patricia's QA Matrix (ST-44 / ST-45)
// and canonical internationalization (English default + PT-BR via locale).

var assert = require("assert");
var childProcess = require("child_process");
var fs = require("fs");
var os = require("os");
var path = require("path");
var Model = require(path.join(__dirname, "..", "plugins", "orbital.doctor", "DoctorModel.js"));
var I18n = require(path.join(__dirname, "..", "plugins", "orbital.doctor", "I18n.js"));

var passed = 0;
function check(name, fn) {
  fn();
  passed++;
  console.log("ok - " + name);
}

// Helper to load fixture JSON
function loadFixture(filename) {
  var fullPath = path.join(__dirname, "fixtures", "doctor", filename);
  return fs.readFileSync(fullPath, "utf8");
}

console.log("Starting omarchy-doctor Model Unit Tests...");

var activeLocale = I18n.detectLocale();
var isPt = activeLocale === "pt";

// 0. I18n Module Core Resolution & Fallback Behavior
check("I18n module detects locale and strictly defaults to English on null, C, en_US", function() {
  // Test fallback on various locale parameters
  assert.strictEqual(I18n.t("SYSTEM HEALTHY", null, "en"), "SYSTEM HEALTHY");
  assert.strictEqual(I18n.t("SYSTEM HEALTHY", null, "C"), "SYSTEM HEALTHY");
  assert.strictEqual(I18n.t("SYSTEM HEALTHY", null, "en_US"), "SYSTEM HEALTHY");
  assert.strictEqual(I18n.t("SYSTEM HEALTHY", null, "en_GB"), "SYSTEM HEALTHY");
  assert.strictEqual(I18n.t("SYSTEM HEALTHY", null, "fr_FR"), "SYSTEM HEALTHY");
  assert.strictEqual(I18n.t("SYSTEM HEALTHY", null, "pt"), "SISTEMA SAUDÁVEL");
  assert.strictEqual(I18n.t("SYSTEM HEALTHY", null, "pt_BR"), "SISTEMA SAUDÁVEL");

  // Parameter formatting
  assert.strictEqual(I18n.t("%d service failed: %s", [1, "test.service"], "en"), "1 service failed: test.service");
  assert.strictEqual(I18n.t("%d service failed: %s", [1, "test.service"], "pt"), "1 serviço com falha: test.service");

  // Relative clock keys
  assert.strictEqual(I18n.t("now", null, "en"), "now");
  assert.strictEqual(I18n.t("now", null, "pt"), "agora");
  assert.strictEqual(I18n.t("%ss ago", [15], "en"), "15s ago");
  assert.strictEqual(I18n.t("%ss ago", [15], "pt"), "há 15s");
});

// 1. Nominal Healthy Scenario (fixture-ok.json)
check("nominal healthy fixture parses cleanly and resolves to 'ok'", function() {
  var raw = loadFixture("fixture-ok.json");
  var parsed = Model.parseState(raw);
  assert.strictEqual(parsed.valid, true, "State should be valid");
  assert.ok(parsed.state !== null, "State object must not be null");

  // Synchronous time check within 10s of updated_at (2026-10-27T20:50:00Z)
  var testNow = Date.parse("2026-10-27T20:50:14.000Z");
  var status = Model.resolveStatus(parsed.state, true, 0, testNow);
  assert.strictEqual(status, "ok", "Healthy state should resolve to 'ok'");

  // Verify active locale
  var tooltip = Model.tooltipFor(parsed.state, status);
  assert.strictEqual(tooltip, isPt ? "omarchy-doctor: Sistema Saudável" : "omarchy-doctor: Healthy System");

  // Verify explicit locale overrides
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "en"), "omarchy-doctor: Healthy System");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "pt"), "omarchy-doctor: Sistema Saudável");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "C"), "omarchy-doctor: Healthy System");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "en_US"), "omarchy-doctor: Healthy System");

  var color = Model.colorForStatus(status, { success: "#7BC29A" });
  assert.strictEqual(color, "#7BC29A");

  var badge = Model.badgeInfo(status);
  assert.strictEqual(badge.text, isPt ? "SISTEMA SAUDÁVEL" : "SYSTEM HEALTHY");
  assert.strictEqual(Model.badgeInfo(status, "en").text, "SYSTEM HEALTHY");
  assert.strictEqual(Model.badgeInfo(status, "pt").text, "SISTEMA SAUDÁVEL");
  assert.strictEqual(Model.badgeInfo(status, "C").text, "SYSTEM HEALTHY");
  assert.strictEqual(Model.badgeInfo(status, "en_US").text, "SYSTEM HEALTHY");

  var sysSummary = Model.systemdStatusSummary(parsed.state.failed_units);
  assert.strictEqual(sysSummary.ok, true);
  assert.strictEqual(sysSummary.count, 0);
  assert.strictEqual(sysSummary.text, isPt ? "Serviços do sistema: todos funcionando" : "System services: all running");
  assert.strictEqual(Model.systemdStatusSummary(parsed.state.failed_units, "en").text, "System services: all running");
  assert.strictEqual(Model.systemdStatusSummary(parsed.state.failed_units, "pt").text, "Serviços do sistema: todos funcionando");

  var smartSummary = Model.smartStatusSummary(parsed.state.smart);
  assert.strictEqual(smartSummary.available, false);
  assert.strictEqual(smartSummary.text, isPt ? "Saúde do disco: requer permissão (pendente)" : "Disk health: needs permission (pending)");
  assert.strictEqual(Model.smartStatusSummary(parsed.state.smart, "en").text, "Disk health: needs permission (pending)");
  assert.strictEqual(Model.smartStatusSummary(parsed.state.smart, "pt").text, "Saúde do disco: requer permissão (pendente)");
});

// 2. Warning Scenario — High Disk Usage 84% (fixture-warn-disk.json)
check("warning disk usage 84% resolves to 'warning'", function() {
  var raw = loadFixture("fixture-warn-disk.json");
  var parsed = Model.parseState(raw);
  assert.strictEqual(parsed.valid, true);

  var testNow = Date.parse("2026-10-27T20:50:10.000Z");
  var status = Model.resolveStatus(parsed.state, true, 0, testNow);
  assert.strictEqual(status, "warning", "84% disk should trigger warning");

  var tooltip = Model.tooltipFor(parsed.state, status);
  assert.strictEqual(tooltip, isPt ? "omarchy-doctor: Atenção (Disco em 84%)" : "omarchy-doctor: Attention (Disk at 84%)");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "en"), "omarchy-doctor: Attention (Disk at 84%)");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "pt"), "omarchy-doctor: Atenção (Disco em 84%)");

  var color = Model.colorForStatus(status, { warning: "#D9B66A" });
  assert.strictEqual(color, "#D9B66A");

  var dColor = Model.diskColor(parsed.state.metrics.disk.percent_used, { warning: "#D9B66A", accent: "#39A9FF" });
  assert.strictEqual(dColor, "#D9B66A", "Disk color should be warning yellow");

  var badge = Model.badgeInfo(status);
  assert.strictEqual(badge.text, isPt ? "ATENÇÃO NECESSÁRIA" : "ATTENTION NEEDED");
  assert.strictEqual(Model.badgeInfo(status, "en").text, "ATTENTION NEEDED");
  assert.strictEqual(Model.badgeInfo(status, "pt").text, "ATENÇÃO NECESSÁRIA");
});

// 3. Critical Scenario — Disk 93% and Failed Systemd Unit (fixture-crit-dual.json)
check("critical dual threshold (disk 93% + failed unit) resolves to 'critical'", function() {
  var raw = loadFixture("fixture-crit-dual.json");
  var parsed = Model.parseState(raw);
  assert.strictEqual(parsed.valid, true);

  var testNow = Date.parse("2026-10-27T20:50:10.000Z");
  var status = Model.resolveStatus(parsed.state, true, 0, testNow);
  assert.strictEqual(status, "critical", "Should resolve to critical");

  var tooltip = Model.tooltipFor(parsed.state, status);
  assert.strictEqual(tooltip, isPt ? "omarchy-doctor: CRÍTICO (1 serviço com falha)" : "omarchy-doctor: CRITICAL (1 failed service)");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "en"), "omarchy-doctor: CRITICAL (1 failed service)");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "pt"), "omarchy-doctor: CRÍTICO (1 serviço com falha)");

  var color = Model.colorForStatus(status, { dangerBase: "#E86A6A" });
  assert.strictEqual(color, "#E86A6A");

  var dColor = Model.diskColor(parsed.state.metrics.disk.percent_used, { dangerBase: "#E86A6A" });
  assert.strictEqual(dColor, "#E86A6A", "93% disk color should be critical danger");

  var sysSummary = Model.systemdStatusSummary(parsed.state.failed_units);
  assert.strictEqual(sysSummary.ok, false);
  assert.strictEqual(sysSummary.count, 1);
  assert.ok(sysSummary.text.indexOf("backup-sync.service") !== -1);
  assert.strictEqual(sysSummary.text, isPt ? "1 serviço com falha: backup-sync.service" : "1 service failed: backup-sync.service");
  assert.strictEqual(Model.systemdStatusSummary(parsed.state.failed_units, "en").text, "1 service failed: backup-sync.service");
  assert.strictEqual(Model.systemdStatusSummary(parsed.state.failed_units, "pt").text, "1 serviço com falha: backup-sync.service");

  var badge = Model.badgeInfo(status);
  assert.strictEqual(badge.text, isPt ? "CONDIÇÃO CRÍTICA" : "CRITICAL CONDITION");
  assert.strictEqual(Model.badgeInfo(status, "en").text, "CRITICAL CONDITION");
  assert.strictEqual(Model.badgeInfo(status, "pt").text, "CONDIÇÃO CRÍTICA");
});

// 4. Stale Data Detection (>60s elapsed without state updates)
check("detects stale state when timestamp exceeds 60s freshness window", function() {
  var raw = loadFixture("fixture-stale.json");
  var parsed = Model.parseState(raw);
  assert.strictEqual(parsed.valid, true);

  // Fixture has updated_at = 2026-10-27T20:30:00Z. Check at 20:50:00Z (20 min later)
  var testNow = Date.parse("2026-10-27T20:50:00.000Z");
  var status = Model.resolveStatus(parsed.state, true, 0, testNow);
  assert.strictEqual(status, "stale", "Elapsed time > 60s must yield 'stale'");

  var tooltip = Model.tooltipFor(parsed.state, status);
  assert.strictEqual(tooltip, isPt ? "omarchy-doctor: Dados Desatualizados" : "omarchy-doctor: Data Stale");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "en"), "omarchy-doctor: Data Stale");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "pt"), "omarchy-doctor: Dados Desatualizados");

  var color = Model.colorForStatus(status, { muted: "#60758C" });
  assert.strictEqual(color, "#60758C");

  var badge = Model.badgeInfo(status);
  assert.strictEqual(badge.text, isPt ? "DADOS DESATUALIZADOS" : "DATA STALE");
  assert.strictEqual(Model.badgeInfo(status, "en").text, "DATA STALE");
  assert.strictEqual(Model.badgeInfo(status, "pt").text, "DADOS DESATUALIZADOS");

  // Recovery test: if time is within 30s of update, should not be stale
  var freshNow = Date.parse("2026-10-27T20:30:25.000Z");
  var recoveredStatus = Model.resolveStatus(parsed.state, true, 0, freshNow);
  assert.strictEqual(recoveredStatus, "ok", "Fresh state recovers to 'ok'");
});

// 5. Corrupt or Truncated JSON Resilience (corrupt-json.json)
check("handles corrupt and truncated JSON gracefully without throwing", function() {
  var raw = loadFixture("corrupt-json.json");
  var parsed = Model.parseState(raw);
  assert.strictEqual(parsed.valid, false, "Corrupt JSON must be flagged invalid");
  assert.strictEqual(parsed.state, null);
  assert.ok(typeof parsed.error === "string");

  var status = Model.resolveStatus(parsed.state, parsed.valid);
  assert.strictEqual(status, "stopped", "Invalid state must resolve to 'stopped'");

  var tooltip = Model.tooltipFor(parsed.state, status);
  assert.strictEqual(tooltip, isPt ? "omarchy-doctor: Monitor Inativo" : "omarchy-doctor: Inactive Monitor");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "en"), "omarchy-doctor: Inactive Monitor");
  assert.strictEqual(Model.tooltipFor(parsed.state, status, "pt"), "omarchy-doctor: Monitor Inativo");

  var badge = Model.badgeInfo(status);
  assert.strictEqual(badge.text, isPt ? "MONITOR DESCONECTADO" : "MONITOR DISCONNECTED");
  assert.strictEqual(Model.badgeInfo(status, "en").text, "MONITOR DISCONNECTED");
  assert.strictEqual(Model.badgeInfo(status, "pt").text, "MONITOR DESCONECTADO");
});

// 6. Missing File / Null / Empty State Resilience
check("handles missing file, empty string or null gracefully", function() {
  var p1 = Model.parseState(null);
  assert.strictEqual(p1.valid, false);
  assert.strictEqual(Model.resolveStatus(p1.state, p1.valid), "stopped");

  var p2 = Model.parseState("");
  assert.strictEqual(p2.valid, false);
  assert.strictEqual(Model.resolveStatus(p2.state, p2.valid), "stopped");

  var p3 = Model.parseState("   ");
  assert.strictEqual(p3.valid, false);
  assert.strictEqual(Model.resolveStatus(p3.state, p3.valid), "stopped");
});

// 7. Daemon Inactive / Service Stopped Check
check("resolves to 'stopped' when service.active is false", function() {
  var raw = loadFixture("fixture-ok.json");
  var parsed = Model.parseState(raw);
  parsed.state.service.active = false;

  var testNow = Date.parse("2026-10-27T20:50:10.000Z");
  var status = Model.resolveStatus(parsed.state, true, 0, testNow);
  assert.strictEqual(status, "stopped", "Inactive daemon must resolve to 'stopped'");
});

// 8. SMART Hardware Health and Sudoers Authorization (fixture-smart-ok.json)
check("correctly parses authorized SMART devices and detects hardware failures", function() {
  var raw = loadFixture("fixture-smart-ok.json");
  var parsed = Model.parseState(raw);
  assert.strictEqual(parsed.valid, true);

  var summary = Model.smartStatusSummary(parsed.state.smart);
  assert.strictEqual(summary.available, true);
  assert.strictEqual(summary.ok, true);
  assert.ok(summary.text.indexOf("/dev/nvme0n1 (PASSED, 34°C)") !== -1);
  assert.ok(summary.text.indexOf("/dev/sda (PASSED, 31°C)") !== -1);
  assert.strictEqual(Model.smartStatusSummary(parsed.state.smart, "en").text,
    "Disks: /dev/nvme0n1 (PASSED, 34°C) • /dev/sda (PASSED, 31°C)");
  assert.strictEqual(Model.smartStatusSummary(parsed.state.smart, "pt").text,
    "Discos: /dev/nvme0n1 (PASSED, 34°C) • /dev/sda (PASSED, 31°C)");

  // Test failing device elevation to critical
  var failingState = JSON.parse(raw);
  failingState.smart.devices[1].failing = true;
  failingState.smart.devices[1].health = "FAILING";
  var testNow = Date.parse("2026-10-27T20:50:10.000Z");
  var critStatus = Model.resolveStatus(failingState, true, 0, testNow);
  assert.strictEqual(critStatus, "critical", "Failing SMART device must elevate macro status to critical");

  var failingSummary = Model.smartStatusSummary(failingState.smart);
  assert.strictEqual(failingSummary.ok, false);
  assert.ok(failingSummary.text.indexOf("sda") !== -1);
  assert.strictEqual(Model.smartStatusSummary(failingState.smart, "en").text,
    "WARNING: disk sda may be about to fail!");
  assert.strictEqual(Model.smartStatusSummary(failingState.smart, "pt").text,
    "ALERTA: o disco sda pode estar prestes a falhar!");
});

// 8b. Multi-disk SMART attribute warnings (sda OK + sdb CRC/Load_Cycle alerts)
check("lists all physical disks and flags SMART attribute warnings", function() {
  var smartWithWarn = {
    available: true,
    devices: [
      {
        device: "sda",
        path: "/dev/sda",
        health: "PASSED",
        failing: false,
        warning: false,
        temperature: "40 °C",
        temperature_celsius: 40,
        alerts: []
      },
      {
        device: "sdb",
        path: "/dev/sdb",
        health: "PASSED",
        failing: false,
        warning: true,
        temperature: "35 °C",
        temperature_celsius: 35,
        alerts: [
          { attribute: "UDMA_CRC_Error_Count", raw_value: 46, delta: 1 },
          { attribute: "Load_Cycle_Count", raw_value: 260390 }
        ]
      }
    ]
  };
  var summaryEn = Model.smartStatusSummary(smartWithWarn, "en");
  assert.strictEqual(summaryEn.available, true);
  assert.strictEqual(summaryEn.ok, false);
  assert.strictEqual(summaryEn.warning, true);
  assert.strictEqual(summaryEn.critical, false);
  assert.strictEqual(summaryEn.devices.length, 2);
  assert.strictEqual(summaryEn.devices[0].device, "sda");
  assert.strictEqual(summaryEn.devices[0].ok, true);
  assert.strictEqual(summaryEn.devices[0].line, "/dev/sda (PASSED, 40 °C)");
  assert.strictEqual(summaryEn.devices[1].device, "sdb");
  assert.strictEqual(summaryEn.devices[1].warning, true);
  assert.ok(summaryEn.devices[1].line.indexOf("UDMA_CRC_Error_Count=46 (+1)") !== -1);
  assert.ok(summaryEn.devices[1].line.indexOf("Load_Cycle_Count=260390") !== -1);
  assert.ok(summaryEn.text.indexOf("/dev/sda") !== -1);
  assert.ok(summaryEn.text.indexOf("/dev/sdb") !== -1);
  assert.strictEqual(Model.smartStatusSummary(smartWithWarn, "pt").text.indexOf("Alerta de disco:"), 0);
});

// 9. PSI (Pressure Stall Information) Graded Color & Thresholds
check("evaluates PSI values and returns proper graded colors", function() {
  var tokens = { alpha: function() { return "#91A4BB"; }, text: "#F4F8FF", warning: "#D9B66A", dangerBase: "#E86A6A" };
  var p = Model.palette(tokens);

  // Normal (< 15%)
  assert.strictEqual(Model.psiColor(0.4, p, 25.0, 15.0), "#91A4BB");
  assert.strictEqual(Model.psiColor(14.9, p, 25.0, 15.0), "#91A4BB");

  // Moderate (15% - 24.9%)
  assert.strictEqual(Model.psiColor(15.0, p, 25.0, 15.0), "#D9B66A");
  assert.strictEqual(Model.psiColor(24.5, p, 25.0, 15.0), "#D9B66A");

  // High / Critical (>= 25%)
  assert.strictEqual(Model.psiColor(25.0, p, 25.0, 15.0), "#E86A6A");
  assert.strictEqual(Model.psiColor(34.2, p, 25.0, 15.0), "#E86A6A");

  // Missing / NaN
  assert.strictEqual(Model.psiColor(null, p, 25.0, 15.0), "#91A4BB");
});

// 10. Byte & Percentage Formatters
check("formatBytes formats correctly across B, KiB, MiB, GiB, TiB", function() {
  assert.strictEqual(Model.formatBytes(null), "N/D");
  assert.strictEqual(Model.formatBytes(undefined), "N/D");
  assert.strictEqual(Model.formatBytes(0), "0 B");
  assert.strictEqual(Model.formatBytes(512), "512 B");
  assert.strictEqual(Model.formatBytes(1024), "1 KiB");
  assert.strictEqual(Model.formatBytes(1572864), "1.5 MiB");
  assert.strictEqual(Model.formatBytes(1932735283), "1.8 GiB");
  assert.strictEqual(Model.formatBytes(274877906944), "256 GiB");
});

check("formatPercent formats properly with fallback", function() {
  assert.strictEqual(Model.formatPercent(null), "N/D");
  assert.strictEqual(Model.formatPercent(55.0), "55%");
  assert.strictEqual(Model.formatPercent(1.23), "1.2%");
});

// 11. Relative Time Calculations
check("relativeTime returns human friendly relative strings", function() {
  var now = 1700000000000;
  assert.strictEqual(Model.relativeTime(null, now), "N/D");

  // Active locale check
  assert.strictEqual(Model.relativeTime(now - 2000, now), isPt ? "agora" : "now");
  assert.strictEqual(Model.relativeTime(now - 14000, now), isPt ? "há 14s" : "14s ago");
  assert.strictEqual(Model.relativeTime(now - 120000, now), isPt ? "há 2m" : "2m ago");
  assert.strictEqual(Model.relativeTime(now - 7200000, now), isPt ? "há 2h" : "2h ago");
  assert.strictEqual(Model.relativeTime(now - 86400000 * 3, now), isPt ? "há 3d" : "3d ago");

  // Explicit English check
  assert.strictEqual(Model.relativeTime(now - 2000, now, "en"), "now");
  assert.strictEqual(Model.relativeTime(now - 14000, now, "en"), "14s ago");
  assert.strictEqual(Model.relativeTime(now - 120000, now, "en"), "2m ago");
  assert.strictEqual(Model.relativeTime(now - 7200000, now, "en"), "2h ago");
  assert.strictEqual(Model.relativeTime(now - 86400000 * 3, now, "en"), "3d ago");

  // Explicit Portuguese check
  assert.strictEqual(Model.relativeTime(now - 2000, now, "pt"), "agora");
  assert.strictEqual(Model.relativeTime(now - 14000, now, "pt"), "há 14s");
  assert.strictEqual(Model.relativeTime(now - 120000, now, "pt"), "há 2m");
  assert.strictEqual(Model.relativeTime(now - 7200000, now, "pt"), "há 2h");
  assert.strictEqual(Model.relativeTime(now - 86400000 * 3, now, "pt"), "há 3d");

  // Fallback checks for null, C, en_US
  assert.strictEqual(Model.relativeTime(now - 14000, now, "C"), "14s ago");
  assert.strictEqual(Model.relativeTime(now - 14000, now, "en_US"), "14s ago");
});

// 12. Strict Icon Verification (Zero Emojis, 100% SVG Symbolic)
check("recentActionIcon returns clean freedesktop SVG names without emojis", function() {
  var pIcon = Model.recentActionIcon("pacman_cache");
  assert.strictEqual(pIcon, "application-x-executable-symbolic");
  assert.ok(!/[\u{1F300}-\u{1F9FF}]/u.test(pIcon), "Icon must not contain emojis");

  var dIcon = Model.recentActionIcon("docker_cache");
  assert.strictEqual(dIcon, "emblem-system-symbolic");
  assert.ok(!/[\u{1F300}-\u{1F9FF}]/u.test(dIcon), "Icon must not contain emojis");

  var jIcon = Model.recentActionIcon("systemd_journal");
  assert.strictEqual(jIcon, "preferences-desktop-appearance-symbolic");
  assert.ok(!/[\u{1F300}-\u{1F9FF}]/u.test(jIcon), "Icon must not contain emojis");
});

// 13. Compressed memory row: shows the RAM it really occupies, never a share of the total RAM
check("compressed memory row is plain language, in RAM terms, and says it is already counted", function() {
  var GIB = 1024 * 1024 * 1024;
  var zram = { memUsedTotal: 5.2 * GIB, origDataSize: 10.5 * GIB };
  var view = Model.compressedMemoryView(zram, "ok", "en");
  assert.strictEqual(view.label, "Compressed memory");
  assert.strictEqual(view.value, "5.2 GiB of RAM");
  assert.strictEqual(view.note,
    "Holds 10.5 GiB of data from idle programs, squeezed to take less room. Already counted in Memory above, not extra.");
  // No percentage anywhere (a share of the 15.5 GiB total read as extra memory in use) ...
  assert.ok(!/%/.test(view.label + view.value + view.note.replace(/%s/g, "")), "no percentage in the row");
  // ... no bare "Compressed" label and no "Compressed <number>" headline
  assert.ok(!/\bCompressed\b(?! memory)/.test(view.label + " " + view.value), "label is never the bare word Compressed");
  assert.ok(!/Compressed\s+[0-9]/.test(view.label + " " + view.value), "no Compressed <number> headline");
  assert.ok(/already counted/i.test(view.note), "mentions that it is already counted");
  // The RAM cost leads: it is the first number, the data held is only in the note
  assert.ok(view.value.indexOf("5.2") === 0 && view.value.indexOf("10.5") === -1);

  var pt = Model.compressedMemoryView(zram, "ok", "pt");
  assert.strictEqual(pt.label, "Memória comprimida");
  assert.strictEqual(pt.value, "5.2 GiB de RAM");
  assert.ok(/Já contada na Memória acima/.test(pt.note));
});

check("compressed memory row handles measuring, failed and not-in-use without a note", function() {
  var measuring = Model.compressedMemoryView(null, "measuring", "en");
  assert.strictEqual(measuring.value, "Measuring…");
  assert.strictEqual(measuring.note, "");
  assert.strictEqual(Model.compressedMemoryView(null, "failed", "en").value, "Not available");
  var idle = Model.compressedMemoryView({ memUsedTotal: 0, origDataSize: 0 }, "ok", "en");
  assert.strictEqual(idle.value, "Not in use");
  assert.strictEqual(idle.note, "");
  assert.strictEqual(Model.compressedMemoryView(null, "failed", "pt").value, "Indisponível");
});

check("compressed memory row: near-zero zram is 'Not in use', small values read in MiB, never 0.0 GiB", function() {
  var MIB = 1024 * 1024;
  var floor = Model.COMPRESSED_MEMORY_NEGLIGIBLE_BYTES;
  assert.strictEqual(floor, 64 * MIB);
  // Measured case: 75.5 MiB of data squeezed into 18.9 MiB of RAM
  var tiny = Model.compressedMemoryView({ memUsedTotal: 18.9 * MIB, origDataSize: 75.5 * MIB }, "ok", "en");
  assert.strictEqual(tiny.value, "Not in use");
  assert.strictEqual(tiny.note, "");
  assert.strictEqual(Model.compressedMemoryView({ memUsedTotal: floor - 1, origDataSize: 200 * MIB }, "ok", "en").value, "Not in use");
  var ptIdle = Model.compressedMemoryView({ memUsedTotal: 18.9 * MIB, origDataSize: 75.5 * MIB }, "ok", "pt");
  assert.strictEqual(ptIdle.value, "Não está em uso");
  // Just above the floor: shown in MiB, never rounded to 0.0 GiB
  var above = Model.compressedMemoryView({ memUsedTotal: 65 * MIB, origDataSize: 260 * MIB }, "ok", "en");
  assert.strictEqual(above.value, "65.0 MiB of RAM");
  assert.ok(/Holds 260\.0 MiB of data/.test(above.note));
  assert.ok(!/0\.0 GiB/.test(above.value + above.note));
  var abovePt = Model.compressedMemoryView({ memUsedTotal: 65 * MIB, origDataSize: 260 * MIB }, "ok", "pt");
  assert.strictEqual(abovePt.value, "65.0 MiB de RAM");
  // Normal case keeps GiB
  var normal = Model.compressedMemoryView({ memUsedTotal: 5.2 * 1024 * MIB, origDataSize: 10.5 * 1024 * MIB }, "ok", "en");
  assert.strictEqual(normal.value, "5.2 GiB of RAM");
});

check("the compressed-memory probe answer parses to RAM cost and data held, junk to null", function() {
  var raw = JSON.stringify({ schema_version: 1, taken_at_ms: 1, cores: 4, memory: { total: 100, available: 50 },
    zram: { mem_used_total: 500, orig_data_size: 1000 }, cpu: { busy_ticks: 1, total_ticks: 2 }, processes: [] });
  var zram = Model.parseCompressedProbe(raw);
  assert.strictEqual(zram.memUsedTotal, 500);
  assert.strictEqual(zram.origDataSize, 1000);
  assert.strictEqual(Model.parseCompressedProbe("not json"), null);
  assert.strictEqual(Model.parseCompressedProbe(""), null);
});

check("every compressed-memory string has a Portuguese entry and the old wording is gone", function() {
  var keys = ["Compressed memory", "%s of RAM", "Measuring…", "Not available", "Not in use",
    "Holds %s of data from idle programs, squeezed to take less room. Already counted in Memory above, not extra."];
  keys.forEach(function(k) {
    assert.notStrictEqual(I18n.t(k, ["1.0 GiB"], "pt"), I18n.t(k, ["1.0 GiB"], "en"), "no Portuguese for: " + k);
  });
  var source = fs.readFileSync(path.join(__dirname, "..", "plugins", "orbital.doctor", "I18n.js"), "utf8");
  ["\"Compressed\":", "holds %s of data\"", "Idle programs are squeezed to take less room"].forEach(function(old) {
    assert.ok(source.indexOf(old) === -1, "stale dictionary entry: " + old);
  });
});

check("the Doctor panel row uses the model view, not a percentage of total RAM", function() {
  var panel = fs.readFileSync(path.join(__dirname, "..", "plugins", "orbital.doctor", "Panel.qml"), "utf8");
  assert.ok(panel.indexOf("root.compressedView.value") !== -1, "row value comes from compressedMemoryView");
  assert.ok(panel.indexOf("root.compressedView.note") !== -1, "row shows the already-counted note");
  assert.ok(!/zramData|zPct|I18n\.t\("Compressed"\)/.test(panel), "old used / total (percent) row is gone");
  assert.ok(panel.indexOf('"--zram"') !== -1, "row is fed by the light --zram collector run");
});

// 14. Floating terminal command quoting (regression for ; splitting in bar.run -> bash -lc)
check("shellQuote and floatingTerminalCommand preserve semicolons, quotes, and expansions", function() {
  assert.strictEqual(Model.shellQuote(null), "''");
  assert.strictEqual(Model.shellQuote("a'b"), "'a'\\''b'");
  assert.strictEqual(Model.floatingTerminalCommand(""), "");
  assert.strictEqual(Model.floatingTerminalCommand("   "), "");
  assert.strictEqual(Model.floatingTerminalCommand(null), "");

  var sample = 'runner=""; p="$HOME/a\'b"; if [[ -x "$p" ]]; then exec "$p"; else echo \'fallback\'; fi';
  var launch = Model.floatingTerminalCommand(sample);
  assert.strictEqual(launch.indexOf("omarchy-launch-floating-terminal-with-presentation '"), 0);
  assert.ok(launch.indexOf("$HOME") !== -1, "$HOME stays unexpanded until terminal bash -c");
  assert.ok(launch.indexOf("'\\''") !== -1, "embedded single quotes are escaped");

  var panel = fs.readFileSync(path.join(__dirname, "..", "plugins", "orbital.doctor", "Panel.qml"), "utf8");
  assert.ok(panel.indexOf("Model.floatingTerminalCommand(") !== -1, "Panel.qml uses Model.floatingTerminalCommand");
  assert.ok(panel.indexOf('"omarchy-launch-floating-terminal-with-presentation " + commandString') === -1,
    "raw unquoted launcher concatenation must not be present");
  assert.ok(panel.indexOf('["foot", "-e", "bash", "-c", cmd]') !== -1, "foot fallback remains intact");
});

check("floatingTerminalCommand delivers semicolons and quotes intact across bash -lc to launcher", function() {
  var tmp = fs.mkdtempSync(path.join(os.tmpdir(), "doctor-term-quote-"));
  try {
    var fakeLauncher = path.join(tmp, "omarchy-launch-floating-terminal-with-presentation");
    fs.writeFileSync(fakeLauncher,
      "#!/usr/bin/env bash\n" +
      "printf 'ARGC=%d\\n' \"$#\"\n" +
      "cmd=\"$*\"\n" +
      "presentation_script=\"omarchy-show-logo; $cmd; code=\\$?; if (( code != 130 )); then omarchy-show-done \\$code; fi\"\n" +
      "bash -c \"$presentation_script\"\n",
      { mode: 0o755 }
    );
    fs.writeFileSync(path.join(tmp, "omarchy-show-logo"), "#!/usr/bin/env bash\necho LOGO_OK\n", { mode: 0o755 });
    fs.writeFileSync(path.join(tmp, "omarchy-show-done"), "#!/usr/bin/env bash\necho DONE_CODE=$1\n", { mode: 0o755 });

    var fakeInspector = path.join(tmp, "systemd-inspector.sh");
    fs.writeFileSync(fakeInspector, "#!/usr/bin/env bash\necho INSPECTOR_RAN:$1\n", { mode: 0o755 });

    var env = Object.assign({}, process.env, {
      PATH: tmp + ":" + process.env.PATH,
      HOME: tmp,
      TEST_TOKEN: "it's;ok"
    });

    // Simulate resolveDoctorScriptCmd(...) with multiple semicolons, quotes, $HOME, and trailing exec
    var resolverCmd =
      'runner=""; p="$HOME/systemd-inspector.sh"; ' +
      'if [[ -x "$p" ]]; then cmd="$p"; else cmd="systemd-inspector.sh"; fi; ' +
      'if [[ -n "$runner" ]]; then exec "$runner" "$cmd"; else exec "$cmd" \'arg with space\'\\\'\'quote\'; fi';

    var r1 = childProcess.spawnSync("bash", ["-lc", Model.floatingTerminalCommand(resolverCmd)], {
      env: env,
      encoding: "utf8"
    });
    assert.strictEqual(r1.status, 0, "resolver command through fake launcher failed: " + r1.stderr);
    assert.ok(r1.stdout.indexOf("ARGC=1\n") !== -1, "launcher must receive exactly 1 argument: " + r1.stdout);
    assert.ok(r1.stdout.indexOf("LOGO_OK\n") !== -1, "logo must run: " + r1.stdout);
    assert.ok(r1.stdout.indexOf("INSPECTOR_RAN:arg with space'quote\n") !== -1,
      "inspector must receive intact arguments without splitting on ;: " + r1.stdout);

    // Command with semicolons, single quotes, double quotes, and env expansion
    var complexCmd = 'echo "first;part"; echo \'second\'\\\'\'part\'; printf "env=%s\\n" "$TEST_TOKEN"';
    var r2 = childProcess.spawnSync("bash", ["-lc", Model.floatingTerminalCommand(complexCmd)], {
      env: env,
      encoding: "utf8"
    });
    assert.strictEqual(r2.status, 0, "complex command failed: " + r2.stderr);
    assert.ok(r2.stdout.indexOf("ARGC=1\n") !== -1);
    assert.ok(r2.stdout.indexOf("first;part\nsecond'part\nenv=it's;ok\n") !== -1,
      "complex quoted command must arrive intact: " + r2.stdout);
    assert.ok(r2.stdout.indexOf("DONE_CODE=0\n") !== -1);

    // Also test against the real system launcher if installed, with GUI terminal stubbed out
    var realLauncher = "/usr/bin/omarchy-launch-floating-terminal-with-presentation";
    if (fs.existsSync(realLauncher)) {
      fs.unlinkSync(fakeLauncher);
      fs.writeFileSync(path.join(tmp, "omarchy-restart-gum"), "# stub\n", { mode: 0o755 });
      fs.writeFileSync(path.join(tmp, "setsid"), "#!/usr/bin/env bash\nexec \"$@\"\n", { mode: 0o755 });
      fs.writeFileSync(path.join(tmp, "uwsm-app"), "#!/usr/bin/env bash\nshift\nexec \"$@\"\n", { mode: 0o755 });
      fs.writeFileSync(path.join(tmp, "xdg-terminal-exec"),
        "#!/usr/bin/env bash\nwhile [[ $# -gt 0 ]]; do if [[ \"$1\" == \"-e\" ]]; then shift; break; fi; shift; done\nexec \"$@\"\n",
        { mode: 0o755 }
      );
      var rReal = childProcess.spawnSync("bash", ["-lc", Model.floatingTerminalCommand(resolverCmd)], {
        env: env,
        encoding: "utf8"
      });
      assert.strictEqual(rReal.status, 0, "real launcher chain failed: " + rReal.stderr);
      assert.ok(rReal.stdout.indexOf("LOGO_OK\n") !== -1, "real launcher ran logo: " + rReal.stdout);
      assert.ok(rReal.stdout.indexOf("INSPECTOR_RAN:arg with space'quote\n") !== -1,
        "real launcher executed full command intact: " + rReal.stdout);
    }
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
});

console.log("SUCCESS: All " + passed + " doctor model tests passed cleanly!");
