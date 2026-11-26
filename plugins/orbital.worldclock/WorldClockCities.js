// City list logic for the world clock, kept Qt-free so it can be unit tested
// under node (scripts/test-worldclock-model.sh).
//
// The list always starts with the system's own time zone. Extra cities come
// from this plugin's entry in shell.json (`"cities"`), never from the theme.

// Extra cities shown when shell.json names none: just the local zone.
var DEFAULT_EXTRA_CITIES = []
// Key of this plugin's entry in shell.json holding the extra cities.
var CONFIG_KEY = "cities"
// Stand-in "zone" of the local row: its clock is read with no TZ override.
var LOCAL_ZONE_KEY = "local"

// Zone names end up inside a shell command, so only IANA-shaped names pass
// (Area/Location[/Sub], letters, digits, _ + -).
var ZONE_PATTERN = /^[A-Za-z0-9_+-]+(\/[A-Za-z0-9_+-]+){0,2}$/

function isValidZone(zone) {
  return typeof zone === "string" && zone !== LOCAL_ZONE_KEY && ZONE_PATTERN.test(zone)
}

// "Area/Some_City" -> "Some City"
function displayName(zone) {
  var segments = String(zone || "").split("/")
  var last = segments[segments.length - 1] || String(zone || "")
  return last.replace(/_/g, " ")
}

// This plugin's entry (`plugins[]` item with the given id) in a parsed shell.json, or null.
function pluginEntryFromConfig(config, pluginId) {
  var list = config && Array.isArray(config.plugins) ? config.plugins : []
  for (var i = 0; i < list.length; i++) {
    if (list[i] && String(list[i].id || "") === String(pluginId)) return list[i]
  }
  return null
}

// Same, from the raw text of shell.json; unreadable or non-JSON text gives null.
function pluginEntryFromText(text, pluginId) {
  try {
    return pluginEntryFromConfig(JSON.parse(String(text || "")), pluginId)
  } catch (e) {
    return null
  }
}

// A configured city is either a zone string or { tz, name? }. Invalid and
// repeated zones are dropped; a missing name is derived from the zone.
function configuredCities(pluginEntry) {
  var raw = pluginEntry && Array.isArray(pluginEntry[CONFIG_KEY]) ? pluginEntry[CONFIG_KEY] : DEFAULT_EXTRA_CITIES
  var seen = {}
  var out = []
  for (var i = 0; i < raw.length; i++) {
    var item = raw[i]
    var zone = typeof item === "string" ? item : (item && item.tz)
    if (!isValidZone(zone) || seen[zone]) continue
    seen[zone] = true
    var name = item && typeof item === "object" && typeof item.name === "string" && item.name.length > 0 ? item.name : displayName(zone)
    out.push({ name: name, tz: zone, local: false })
  }
  return out
}

// Local row first (named after the system zone once known), then the extras
// minus the one that duplicates the local zone.
function buildCities(localZone, extras, fallbackLocalName) {
  var list = [{ name: localZone ? displayName(localZone) : fallbackLocalName, tz: LOCAL_ZONE_KEY, local: true }]
  for (var i = 0; i < extras.length; i++) {
    if (extras[i].tz !== localZone) list.push(extras[i])
  }
  return list
}

if (typeof module !== "undefined") {
  module.exports = {
    DEFAULT_EXTRA_CITIES: DEFAULT_EXTRA_CITIES,
    CONFIG_KEY: CONFIG_KEY,
    LOCAL_ZONE_KEY: LOCAL_ZONE_KEY,
    isValidZone: isValidZone,
    pluginEntryFromConfig: pluginEntryFromConfig,
    pluginEntryFromText: pluginEntryFromText,
    displayName: displayName,
    configuredCities: configuredCities,
    buildCities: buildCities
  }
}
