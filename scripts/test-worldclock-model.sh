#!/usr/bin/env bash
# Node unit test of the world clock's city list (needs node; the widget itself does not):
# neutral default, cities read from shell.json, nothing personal shipped in the plugin.
set -euo pipefail
cd "$(dirname "$0")/../plugins/orbital.worldclock"
node -e '
const M = require("./WorldClockCities.js"), assert = require("assert");
const names = (l) => l.map((c) => c.name).join(",");
// No config: only the local zone, and nothing is hardcoded in the default.
assert.deepStrictEqual(M.DEFAULT_EXTRA_CITIES, []);
assert.deepStrictEqual(M.configuredCities(null), []);
assert.deepStrictEqual(M.configuredCities({ id: "orbital.worldclock" }), []);
let list = M.buildCities("", M.configuredCities(null), "Local");
assert.deepStrictEqual(list, [{ name: "Local", tz: "local", local: true }]);
list = M.buildCities("Europe/Berlin", [], "Local");
assert.strictEqual(list.length, 1); assert.strictEqual(list[0].name, "Berlin"); assert.strictEqual(list[0].local, true);
// Configured cities: strings or { tz, name }, order kept, names derived or explicit.
const entry = { id: "orbital.worldclock", cities: ["Asia/Tokyo", { tz: "America/New_York", name: "NYC" }, { tz: "America/Sao_Paulo" }] };
const extras = M.configuredCities(entry);
assert.strictEqual(names(extras), "Tokyo,NYC,Sao Paulo");
assert.ok(extras.every((c) => c.local === false));
assert.strictEqual(names(M.buildCities("Europe/Berlin", extras, "Local")), "Berlin,Tokyo,NYC,Sao Paulo");
// The local zone is not listed twice, and duplicates collapse.
assert.strictEqual(names(M.buildCities("Asia/Tokyo", extras, "Local")), "Tokyo,NYC,Sao Paulo");
assert.strictEqual(M.configuredCities({ cities: ["Asia/Tokyo", "Asia/Tokyo"] }).length, 1);
// Zone names reach a shell command: anything not IANA-shaped is dropped.
for (const bad of ["", "local", "a b", "Asia/Tokyo; rm -rf ~", "$(id)", "../etc", "A/B/C/D", 42, null, {}])
  assert.strictEqual(M.isValidZone(bad), false, String(bad));
for (const good of ["UTC", "Asia/Tokyo", "America/Argentina/Buenos_Aires", "Etc/GMT+3"])
  assert.strictEqual(M.isValidZone(good), true, good);
assert.deepStrictEqual(M.configuredCities({ cities: ["x; id", { tz: 5 }, null, "Asia/Tokyo"] }).map((c) => c.tz), ["Asia/Tokyo"]);
assert.deepStrictEqual(M.configuredCities({ cities: "Asia/Tokyo" }), []);
// This plugin's entry is found in a parsed shell.json or in its raw text; anything else is null.
const cfg = { version: 1, plugins: [{ id: "orbital.tray" }, entry] };
assert.strictEqual(M.pluginEntryFromConfig(cfg, "orbital.worldclock"), entry);
assert.strictEqual(M.pluginEntryFromConfig(cfg, "orbital.other"), null);
for (const bad of [null, undefined, {}, { plugins: "x" }, { plugins: [null, 3, {}] }]) assert.strictEqual(M.pluginEntryFromConfig(bad, "orbital.worldclock"), null);
assert.deepStrictEqual(M.pluginEntryFromText(JSON.stringify(cfg), "orbital.worldclock"), entry);
for (const bad of ["", "{ nope", "null", "[]", undefined]) assert.strictEqual(M.pluginEntryFromText(bad, "orbital.worldclock"), null);
console.log("ok   - world clock: local zone first, cities from shell.json, unsafe zones dropped");'
# The theme must not carry anyone'"'"'s cities: the plugin source names no zone at all.
if grep -nE '(Africa|America|Antarctica|Asia|Atlantic|Australia|Europe|Indian|Pacific)/[A-Za-z_]+' WorldClock.qml WorldClockCities.js manifest.json; then
  echo "FAIL - a hardcoded city/zone is shipped in the world clock plugin"; exit 1
fi
echo "ok   - no hardcoded city in the world clock plugin"
