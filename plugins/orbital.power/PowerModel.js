// Pure power-state visibility rules for orbital.power.
// No QML types and no globals so unit tests run under Node.

function parseSysfsPowerState(acOnlineText, batteryStatusText, batteryPresentText) {
  var acRaw = String(acOnlineText === undefined || acOnlineText === null ? "" : acOnlineText).trim()
  var statusRaw = String(batteryStatusText === undefined || batteryStatusText === null ? "" : batteryStatusText).trim().toLowerCase()
  var presentRaw = String(batteryPresentText === undefined || batteryPresentText === null ? "" : batteryPresentText).trim()

  var batteryPresent = presentRaw === "" ? statusRaw !== "" : presentRaw === "1"
  var powerSupplyOnline = acRaw === "1" ? true : (acRaw === "0" ? false : null)
  var onBattery = false
  if (batteryPresent) {
    if (statusRaw === "discharging") onBattery = true
    else if (statusRaw === "charging" || statusRaw === "full" || statusRaw === "not charging") onBattery = false
    else if (powerSupplyOnline !== null) onBattery = !powerSupplyOnline
  }

  return {
    batteryPresent: batteryPresent,
    onBattery: onBattery,
    powerSupplyOnline: powerSupplyOnline,
    batteryStatus: statusRaw
  }
}

function isDischargingPowerState(state) {
  if (!state || state.batteryPresent === false) return false
  if (typeof state.onBattery === "boolean") return state.onBattery
  var status = String(state.batteryStatus || "").trim().toLowerCase()
  if (status === "discharging") return true
  if (status === "charging" || status === "full" || status === "not charging") return false
  if (typeof state.powerSupplyOnline === "boolean") return !state.powerSupplyOnline
  return false
}

// Show the power icon on the bar only while discharging on battery (when
// showOnlyOnBattery is enabled, the default). Desktops without a battery stay
// hidden in both modes, matching built-in omarchy.power.
function shouldShowPowerInBar(state, showOnlyOnBattery) {
  if (!state || !state.batteryPresent) return false
  if (showOnlyOnBattery === false) return true
  return isDischargingPowerState(state)
}

if (typeof module !== "undefined") {
  module.exports = {
    parseSysfsPowerState: parseSysfsPowerState,
    isDischargingPowerState: isDischargingPowerState,
    shouldShowPowerInBar: shouldShowPowerInBar
  }
}
