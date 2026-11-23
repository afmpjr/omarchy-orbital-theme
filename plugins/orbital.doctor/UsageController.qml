import QtQuick
import Quickshell.Io
import "DoctorModel.js" as Model
import "I18n.js" as I18n

// UsageController.qml - collector scheduling and data for the usage view
// (design/doctor-usage-panel.md sections 6 and 9). No layout in here.
//
// The collector (usage-snapshot.py) runs ONLY while the Doctor is open, the usage view is on
// screen and updates are not paused (`collecting`). Runs never overlap, a run is killed after
// Model.USAGE_TIMEOUT_MS, and closing the view (or the Doctor) kills a run in flight and drops its
// answer. All numbers and wording come from DoctorModel.js; this file only moves them around.
Item {
  id: ctl
  visible: false

  // ---- Inputs ----
  property bool panelOpen: false          // the Doctor is open
  property bool viewOpen: false           // the usage view is shown (beside the Doctor or instead of it)
  property bool paused: false
  // function(argsString) -> shell command line that runs the collector (Panel.qml resolves the path)
  property var resolveCommand: null
  // function(argsString) -> shell command line that runs scripts/usage-terminate.py
  property var resolveTerminateCommand: null
  property var limits: ({})               // Model.criticalLimits(): warning and critical memory tiers
  property var sort: Model.USAGE_DEFAULT_SORT
  property bool orderFrozen: false        // pointer over the list or a row focused: keep the order

  // ---- Outputs ----
  property var programsByKey: ({})        // values update in place on every refresh
  property var orderKeys: []              // changes only when the order really changes
  property var maxima: ({ memory: 0, cpu: 0 })
  property var summary: null
  property bool measuring: true
  property bool hasSnapshot: false
  property bool hasFailure: false
  property string failureKind: ""
  property int failureExit: 0
  property double lastOkAt: 0
  property double now: Date.now()
  property var terminateState: Model.usageTerminateInitialState()
  readonly property bool hasConfirmTerminate: Model.usageTerminateHasConfirm(terminateState)
  readonly property bool terminateInteracting: Model.usageTerminateIsBusy(terminateState)

  readonly property bool active: panelOpen && viewOpen
  readonly property bool collecting: Model.usageCollectorShouldRun({ opened: panelOpen, usageOpen: viewOpen, paused: paused })
  readonly property bool running: proc.running
  readonly property int programCount: orderKeys.length
  readonly property double ageMs: lastOkAt > 0 ? Math.max(0, now - lastOkAt) : 0
  readonly property var errorInfo: Model.usageErrorInfo(failureKind, failureExit)
  readonly property string viewState: Model.usageViewState({
    hasSnapshot: hasSnapshot, hasFailure: hasFailure, programCount: programCount,
    measuring: measuring, paused: paused, ageMs: ageMs
  })

  // ---- Private run state ----
  property var _prev: null
  property var _memo: ({})
  property var _grouped: []
  property var _order: null
  property int _runIndex: 0
  property bool _pssDisabled: false
  property double _startedAt: 0
  property int _exitCode: -1
  property bool _exitSeen: false
  property bool _streamDone: false
  property bool _handled: true
  property bool _timedOut: false
  property string _orderSignature: ""
  property bool _refreshQueued: false

  // ---- Private terminate state ----
  property string _termActiveId: ""
  property bool _termHandled: true
  property bool _termExitSeen: false
  property bool _termStreamDone: false
  property int _termExitCode: -1
  property string _stopPollTargetId: ""
  property var _stopPollUnits: []
  property bool _stopPollHandled: true
  property bool _stopPollExitSeen: false
  property bool _stopPollStreamDone: false
  property int _stopPollExitCode: -1

  onActiveChanged: {
    if (active) reset()
    else halt()
  }

  // Resuming after a pause: the old snapshot is too far back to diff against, measure again
  onPausedChanged: {
    if (!paused) _prev = null
  }

  onSortChanged: resort()

  function reset() {
    _prev = null
    _memo = ({})
    _grouped = []
    _order = null
    _runIndex = 0
    _pssDisabled = false
    _orderSignature = ""
    programsByKey = ({})
    orderKeys = []
    maxima = ({ memory: 0, cpu: 0 })
    summary = null
    measuring = true
    hasSnapshot = false
    hasFailure = false
    failureKind = ""
    failureExit = 0
    lastOkAt = 0
    now = Date.now()
    _refreshQueued = false
    terminateState = Model.usageTerminateInitialState()
  }

  function halt() {
    timeout.stop()
    grace.stop()
    termTimeout.stop()
    termGrace.stop()
    stopPollTimer.stop()
    _handled = true
    _termHandled = true
    _termActiveId = ""
    _stopPollHandled = true
    _stopPollTargetId = ""
    _stopPollUnits = []
    if (proc.running) proc.running = false
    if (stopPollProc.running) stopPollProc.running = false
    reset()
  }

  // "Try again": run now. With no data at all the view goes back to loading.
  function retry() {
    if (!hasSnapshot) hasFailure = false
    tick.restart()
  }

  // Immediate refresh after terminating processes (works even while paused).
  function refreshNow() {
    if (!active) return
    if (proc.running) {
      _refreshQueued = true
      return
    }
    startRun(true)
  }

  function startRun(force) {
    if (!resolveCommand) return
    if (force) {
      if (!active || proc.running) return
    } else {
      if (!Model.usageMayStartRun({ opened: panelOpen, usageOpen: viewOpen, paused: paused, running: proc.running })) return
    }
    var args = Model.usageCollectorArgs(_runIndex, _pssDisabled)
    _startedAt = Date.now()
    _timedOut = false
    _exitSeen = false
    _streamDone = false
    _exitCode = -1
    _handled = false
    proc.command = ["bash", "-c", resolveCommand(args.join(" "))]
    timeout.restart()
    proc.running = true
  }

  function maybeFinish() {
    if (_handled || !_exitSeen || !_streamDone) return
    _handled = true
    finishRun()
  }

  function finishRun() {
    timeout.stop()
    grace.stop()
    if (!active || _timedOut) return
    if (_exitCode !== 0) {
      fail("exit", _exitCode)
    } else {
      ingest(collector.text, Date.now() - _startedAt)
    }
    if (_refreshQueued) {
      _refreshQueued = false
      Qt.callLater(function() { startRun(true) })
    }
  }

  function fail(kind, code) {
    hasFailure = true
    failureKind = kind
    failureExit = code
    // A run that timed out or failed was probably the expensive one: stop asking for PSS
    if (kind === "timeout") _pssDisabled = true
  }

  function ingest(text, durationMs) {
    var parsed = Model.parseUsageSnapshot(text)
    if (!parsed.ok) {
      fail("invalid", 0)
      return
    }
    var g = Model.groupUsage(parsed.snapshot, _prev, _memo, { limits: limits, pssDisabled: _pssDisabled })
    _prev = parsed.snapshot
    _memo = g.memo
    if (Model.usageRunTooSlow(durationMs)) _pssDisabled = true
    _grouped = g.programs
    var byKey = {}
    g.programs.forEach(function(p) { byKey[p.key] = p })
    programsByKey = byKey
    _order = Model.resolveUsageOrder(g.programs, sort, _order, orderFrozen)
    setOrder(_order)
    maxima = Model.usageColumnMaxima(g.programs)
    summary = g.summary
    measuring = g.measuring
    hasSnapshot = true
    hasFailure = false
    failureKind = ""
    lastOkAt = Date.now()
    now = lastOkAt
    _runIndex += 1
    _pruneTerminate(g.programs)
  }

  function _pruneTerminate(programs) {
    var ids = []
    programs.forEach(function(p) {
      ids.push(Model.usageGroupTargetId(p.key))
      if (Array.isArray(p.processes)) {
        p.processes.forEach(function(pr) {
          ids.push(Model.usageProcessTargetId(pr.pid, pr.startTicks))
        })
      }
    })
    var res = Model.usageTerminateTransition(terminateState, {
      type: "PRUNE",
      presentIds: ids,
      programs: programs,
      locale: I18n.detectLocale()
    }, Date.now())
    terminateState = res.state
  }

  function _resolveGroupContext(targetId) {
    var id = String(targetId || "")
    if (id.indexOf("group:") === 0) {
      var key = id.slice("group:".length)
      var prog = programsByKey[key]
      if (!prog) return { groupKey: key, groupPids: [], targetName: key, isProtected: false }
      var pids = Array.isArray(prog.processes) ? prog.processes.map(function(pr) { return pr.pid }) : []
      return {
        groupKey: key,
        groupPids: pids,
        targetName: prog.name || key,
        isProtected: Model.isUsageProgramProtected(prog)
      }
    }
    if (id.indexOf("proc:") === 0) {
      var parts = id.split(":")
      var pid = Number(parts[1])
      var ticks = Number(parts[2] || 0)
      var ctx = null
      Object.keys(programsByKey).some(function(k) {
        var prList = programsByKey[k] && programsByKey[k].processes ? programsByKey[k].processes : []
        return prList.some(function(pr) {
          if (Number(pr.pid) === pid && Number(pr.startTicks || 0) === ticks) {
            ctx = {
              groupKey: k,
              groupPids: prList.map(function(item) { return item.pid }),
              targetName: pr.label || pr.comm || pr.exe || k,
              isProtected: Model.isUsageProcessProtected(pr)
            }
            return true
          }
          return false
        })
      })
      if (ctx) return ctx
    }
    return { groupKey: "", groupPids: [], targetName: "", isProtected: false }
  }

  function _normaliseTargets(targets) {
    if (!targets || typeof targets === "string" || typeof targets.length !== "number") return []
    var out = []
    for (var i = 0; i < targets.length; i++) {
      if (targets[i]) out.push(targets[i])
    }
    return out
  }

  function pressTerminate(targetId, targets, memoryBytes, estimated) {
    var entry = Model.usageTerminateEntry(terminateState, targetId)
    var aboutToRun = entry && (entry.phase === "confirm" || entry.phase === "stopConfirm" || entry.phase === "startConfirm" || entry.phase === "forceConfirm" || entry.phase === "error")
    if (aboutToRun && termProc.running) return
    var ctx = _resolveGroupContext(targetId)
    var res = Model.usageTerminateTransition(terminateState, {
      type: "PRESS",
      targetId: targetId,
      targets: _normaliseTargets(targets),
      memoryBytes: memoryBytes,
      estimated: estimated,
      groupKey: ctx.groupKey,
      groupPids: ctx.groupPids,
      targetName: ctx.targetName,
      isProtected: ctx.isProtected,
      locale: I18n.detectLocale()
    }, Date.now())
    terminateState = res.state
    _handleTermEffect(res.effect)
  }

  function pressStopService(targetId) {
    if (termProc.running) return
    var res = Model.usageTerminateTransition(terminateState, {
      type: "STOP_SERVICE",
      targetId: targetId,
      locale: I18n.detectLocale()
    }, Date.now())
    terminateState = res.state
  }

  function pressStartService(targetId) {
    if (termProc.running) return
    var res = Model.usageTerminateTransition(terminateState, {
      type: "START_SERVICE",
      targetId: targetId,
      locale: I18n.detectLocale()
    }, Date.now())
    terminateState = res.state
  }

  function pressTerminateById(targetId) {
    var id = String(targetId || "")
    if (id.indexOf("group:") === 0) {
      var key = id.slice("group:".length)
      var prog = programsByKey[key]
      if (!prog) return
      pressTerminate(id, Model.usageTargetsForProgram(prog), prog.memoryBytes, prog.estimated)
      return
    }
    if (id.indexOf("proc:") === 0) {
      var parts = id.split(":")
      var pid = Number(parts[1])
      var ticks = Number(parts[2] || 0)
      var found = null
      Object.keys(programsByKey).some(function(k) {
        var prList = programsByKey[k] && programsByKey[k].processes ? programsByKey[k].processes : []
        return prList.some(function(pr) {
          if (Number(pr.pid) === pid && Number(pr.startTicks || 0) === ticks) {
            found = { proc: pr, exe: programsByKey[k].exe }
            return true
          }
          return false
        })
      })
      if (!found) return
      pressTerminate(id, [{
        pid: found.proc.pid,
        startTicks: found.proc.startTicks,
        exe: found.exe,
        comm: found.proc.comm,
        unit: found.proc.unit || ""
      }], found.proc.memoryBytes, found.proc.estimated)
    }
  }

  function cancelTerminate(targetId) {
    var res = Model.usageTerminateTransition(terminateState, { type: "CANCEL", targetId: targetId || "" }, Date.now())
    terminateState = res.state
  }

  function dismissTerminate(targetId) {
    var res = Model.usageTerminateTransition(terminateState, { type: "DISMISS", targetId: targetId }, Date.now())
    terminateState = res.state
  }

  function _runTerminateArgv(targetId, argv, timeoutMs) {
    if (!resolveTerminateCommand || termProc.running || argv.length === 0) {
      var failRes = Model.usageTerminateTransition(terminateState, {
        type: "FINISH", targetId: targetId, exitCode: 1, stdout: "", locale: I18n.detectLocale()
      }, Date.now())
      terminateState = failRes.state
      return
    }
    _termActiveId = targetId
    _termHandled = false
    _termExitSeen = false
    _termStreamDone = false
    _termExitCode = -1
    termTimeout.interval = timeoutMs || Model.USAGE_TERMINATE_TIMEOUT_MS
    termProc.command = ["bash", "-c", resolveTerminateCommand(argv.join(" "))]
    termTimeout.restart()
    termProc.running = true
  }

  function _startTerminate(effect) {
    _runTerminateArgv(effect.targetId, Model.usageTerminateArgv(effect.targets, effect.signal), Model.USAGE_TERMINATE_TIMEOUT_MS)
  }

  function _startStopUnit(effect) {
    _runTerminateArgv(effect.targetId, Model.usageStopServiceArgv(effect.targets, effect.units, { noWait: true }), Model.USAGE_TERMINATE_TIMEOUT_MS)
  }

  function _startStartUnit(effect) {
    _runTerminateArgv(effect.targetId, Model.usageStartServiceArgv(effect.units), Model.USAGE_START_SERVICE_TIMEOUT_MS)
  }

  function _handleTermEffect(effect) {
    if (!effect) return
    if (effect.type === "RUN") {
      _startTerminate(effect)
    } else if (effect.type === "RUN_STOP_UNIT") {
      _startStopUnit(effect)
    } else if (effect.type === "RUN_START_UNIT") {
      _startStartUnit(effect)
    } else if (effect.type === "POLL_STOP_UNIT") {
      _stopPollTargetId = effect.targetId
      _stopPollUnits = effect.units || []
      stopPollTimer.interval = effect.intervalMs || Model.USAGE_STOP_SERVICE_POLL_MS
      stopPollTimer.restart()
    } else if (effect.type === "REFRESH") {
      refreshNow()
    }
  }

  function _maybeFinishTerminate() {
    if (_termHandled || !_termExitSeen || !_termStreamDone) return
    _termHandled = true
    _finishTerminate()
  }

  function _finishTerminate() {
    termTimeout.stop()
    termGrace.stop()
    var tid = _termActiveId
    _termActiveId = ""
    if (!tid) return
    var res = Model.usageTerminateTransition(terminateState, {
      type: "FINISH",
      targetId: tid,
      exitCode: _termExitCode,
      stdout: termCollector.text,
      locale: I18n.detectLocale()
    }, Date.now())
    terminateState = res.state
    _handleTermEffect(res.effect)
  }

  function _startStopPoll() {
    if (!active || !resolveTerminateCommand || stopPollProc.running || !_stopPollTargetId || !_stopPollUnits || _stopPollUnits.length === 0) return
    var argv = Model.usageCheckUnitArgv(_stopPollUnits)
    if (argv.length === 0) return
    _stopPollHandled = false
    _stopPollExitSeen = false
    _stopPollStreamDone = false
    _stopPollExitCode = -1
    stopPollProc.command = ["bash", "-c", resolveTerminateCommand(argv.join(" "))]
    stopPollProc.running = true
  }

  function _maybeFinishStopPoll() {
    if (_stopPollHandled || !_stopPollExitSeen || !_stopPollStreamDone) return
    _stopPollHandled = true
    _finishStopPoll()
  }

  function _finishStopPoll() {
    stopPollGrace.stop()
    var tid = _stopPollTargetId
    _stopPollTargetId = ""
    _stopPollUnits = []
    if (!tid) return
    var res = Model.usageTerminateTransition(terminateState, {
      type: "FINISH",
      targetId: tid,
      exitCode: _stopPollExitCode,
      stdout: stopPollCollector.text,
      locale: I18n.detectLocale()
    }, Date.now())
    terminateState = res.state
    _handleTermEffect(res.effect)
  }

  // Immediate re-sort when the user changes the sort (never frozen)
  function resort() {
    if (_grouped.length === 0) return
    _order = Model.resolveUsageOrder(_grouped, sort, null, false)
    setOrder(_order)
  }

  // Only assign when the sequence changed, so the list keeps its rows (and focus) otherwise
  function setOrder(keys) {
    var sig = keys.join("\u0001")
    if (sig === _orderSignature) return
    _orderSignature = sig
    orderKeys = keys.slice()
  }

  Timer {
    id: tick
    interval: Model.USAGE_REFRESH_MS
    repeat: true
    triggeredOnStart: true
    running: ctl.collecting
    onTriggered: ctl.startRun()
  }

  // Relative "Updated N s ago" text stays alive between collector runs
  Timer {
    interval: 1000
    repeat: true
    running: ctl.active
    onTriggered: ctl.now = Date.now()
  }

  Timer {
    id: timeout
    interval: Model.USAGE_TIMEOUT_MS
    repeat: false
    onTriggered: {
      if (ctl._handled) return
      ctl._handled = true
      ctl._timedOut = true
      proc.running = false
      ctl.fail("timeout", 0)
    }
  }

  // The stream can finish a moment after the exit (or the other way round): finish with what we have
  Timer {
    id: grace
    interval: 800
    repeat: false
    onTriggered: {
      if (ctl._handled) return
      ctl._handled = true
      ctl.finishRun()
    }
  }

  Timer {
    id: termTick
    interval: 500
    repeat: true
    running: ctl.active && Object.keys(ctl.terminateState.entries || {}).length > 0
    onTriggered: {
      var res = Model.usageTerminateTransition(ctl.terminateState, { type: "TICK", nowMs: Date.now() }, Date.now())
      ctl.terminateState = res.state
    }
  }

  Timer {
    id: termTimeout
    interval: Model.USAGE_TERMINATE_TIMEOUT_MS
    repeat: false
    onTriggered: {
      if (ctl._termHandled) return
      ctl._termHandled = true
      var tid = ctl._termActiveId
      ctl._termActiveId = ""
      termProc.running = false
      if (tid) {
        var res = Model.usageTerminateTransition(ctl.terminateState, {
          type: "TIMEOUT", targetId: tid, locale: I18n.detectLocale()
        }, Date.now())
        ctl.terminateState = res.state
      }
    }
  }

  Timer {
    id: termGrace
    interval: 800
    repeat: false
    onTriggered: {
      if (ctl._termHandled) return
      ctl._termHandled = true
      ctl._finishTerminate()
    }
  }

  Timer {
    id: stopPollTimer
    interval: Model.USAGE_STOP_SERVICE_POLL_MS
    repeat: false
    onTriggered: ctl._startStopPoll()
  }

  Timer {
    id: stopPollGrace
    interval: 800
    repeat: false
    onTriggered: {
      if (ctl._stopPollHandled) return
      ctl._stopPollHandled = true
      ctl._finishStopPoll()
    }
  }

  Process {
    id: stopPollProc
    command: []
    stdout: StdioCollector {
      id: stopPollCollector
      onStreamFinished: {
        ctl._stopPollStreamDone = true
        ctl._maybeFinishStopPoll()
      }
    }
    onExited: function(exitCode, exitStatus) {
      ctl._stopPollExitCode = exitCode
      ctl._stopPollExitSeen = true
      stopPollGrace.restart()
      ctl._maybeFinishStopPoll()
    }
  }

  Process {
    id: termProc
    command: []
    stdout: StdioCollector {
      id: termCollector
      onStreamFinished: {
        ctl._termStreamDone = true
        ctl._maybeFinishTerminate()
      }
    }
    onExited: function(exitCode, exitStatus) {
      ctl._termExitCode = exitCode
      ctl._termExitSeen = true
      termGrace.restart()
      ctl._maybeFinishTerminate()
    }
  }

  Process {
    id: proc
    command: []
    stdout: StdioCollector {
      id: collector
      onStreamFinished: {
        ctl._streamDone = true
        ctl.maybeFinish()
      }
    }
    onExited: function(exitCode, exitStatus) {
      ctl._exitCode = exitCode
      ctl._exitSeen = true
      grace.restart()
      ctl.maybeFinish()
    }
  }
}
