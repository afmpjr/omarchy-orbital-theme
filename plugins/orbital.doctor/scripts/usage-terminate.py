#!/usr/bin/env python3
"""usage-terminate.py - safely signal validated user processes for the Usage panel.

Python 3 standard library only, no root, prints exactly one JSON object on stdout:
  {"signalled": [pid, ...], "skipped": [{"pid": pid, "reason": "..."}], "alive_after": [pid, ...], "units": {"pid": "unit.service"}}

Usage:
  usage-terminate.py --target PID:START_TICKS [--target ...] [--signal TERM|KILL]
                     [--wait-ms MS] [--dry-run] [--exclude-pid PID] [--proc-root DIR]
  usage-terminate.py --stop-unit UNIT [--stop-unit ...] --target PID:START_TICKS [--target ...]
                     [--no-wait] [--poll-ms MS] [--wait-ms MS] [--dry-run]
                     [--exclude-pid PID] [--proc-root DIR]
  usage-terminate.py --check-unit UNIT [--check-unit ...]
  usage-terminate.py --start-unit UNIT [--start-unit ...] [--wait-ms MS] [--dry-run]
  usage-terminate.py --help
"""
import json
import os
import re
import signal
import subprocess
import sys
import time

# Protected desktop-session and monitor processes (lowercase names; keep aligned with DoctorModel.js).
PROTECTED_EXES = frozenset({
    "hyprland",
    "quickshell",
    "systemd",
    "pipewire",
    "wireplumber",
    "dbus-daemon",
    "usage-terminate.py",
    "usage-snapshot.py",
})
PROTECTED_COMMS = frozenset({
    "hyprland",
    "quickshell",
    "systemd",
    "pipewire",
    "wireplumber",
    "dbus-daemon",
    "usage-terminate",
    "usage-snapshot",
})
PROTECTED_UNIT_PREFIXES = (
    "hyprland",
    "quickshell",
    "systemd",
    "pipewire",
    "wireplumber",
    "dbus",
)

# Named constants for systemd user service control (never root/sudo).
SYSTEMCTL_CMD = "systemctl"
SYSTEMCTL_USER_FLAG = "--user"
SYSTEMCTL_STOP_VERB = "stop"
SYSTEMCTL_START_VERB = "start"
SYSTEMCTL_SHOW_VERB = "show"
SYSTEMCTL_NO_BLOCK_FLAG = "--no-block"
SYSTEMCTL_SHOW_PROPS = "ActiveState,SubState,Result,ExecMainStatus,TimeoutStopUSec"
UNIT_NAME_RE = re.compile(r"^[A-Za-z0-9:_.@-]+\.service$")
STOP_UNIT_POLL_INTERVAL_MS = 500
MIN_POLL_INTERVAL_MS = 10
MAX_POLL_INTERVAL_MS = 5000
STOP_UNIT_TIMEOUT_MARGIN_S = 5.0
DEFAULT_STOP_UNIT_TIMEOUT_S = 30.0
MAX_STOP_UNIT_TIMEOUT_S = 120.0
DEFAULT_START_UNIT_TIMEOUT_S = 15.0
SYSTEMCTL_COMMAND_TIMEOUT_S = 5.0
CLEAN_STOP_EXIT_STATUSES = frozenset({130, 143})
ACTIVE_STOPPING_STATES = frozenset({"deactivating", "active", "activating", "reloading"})

DURATION_TOKEN_RE = re.compile(r"(\d+(?:\.\d+)?)\s*([a-zA-Z]+)")
DURATION_UNIT_SECONDS = {
    "us": 1e-6,
    "usec": 1e-6,
    "ms": 1e-3,
    "msec": 1e-3,
    "s": 1.0,
    "sec": 1.0,
    "second": 1.0,
    "seconds": 1.0,
    "m": 60.0,
    "min": 60.0,
    "minute": 60.0,
    "minutes": 60.0,
    "h": 3600.0,
    "hr": 3600.0,
    "hour": 3600.0,
    "hours": 3600.0,
    "d": 86400.0,
    "day": 86400.0,
    "days": 86400.0,
}

# Hard safety invariants that are never relaxed.
RESERVED_PIDS = frozenset({1})
ROOT_UID = 0

DEFAULT_TERM_WAIT_MS = 5000
DEFAULT_KILL_WAIT_MS = 500
POLL_INTERVAL_MS = 100
MAX_WAIT_MS = 30000

ALLOWED_SIGNALS = {
    "TERM": signal.SIGTERM,
    "SIGTERM": signal.SIGTERM,
    "KILL": signal.SIGKILL,
    "SIGKILL": signal.SIGKILL,
}


def read_text(path):
    """Read a small /proc text file using raw os.open/os.read."""
    fd = os.open(path, os.O_RDONLY)
    try:
        chunks = []
        while True:
            chunk = os.read(fd, 65536)
            if not chunk:
                break
            chunks.append(chunk)
    finally:
        os.close(fd)
    return b"".join(chunks).decode("utf-8", "replace")


def parse_stat(text):
    """Return (comm, state, start_ticks) from /proc/<pid>/stat."""
    close_idx = text.rfind(")")
    open_idx = text.find("(")
    if open_idx == -1 or close_idx <= open_idx:
        raise ValueError("malformed stat")
    comm = text[open_idx + 1 : close_idx]
    rest = text[close_idx + 2 :].split()
    state = rest[0]
    start_ticks = int(rest[19])
    return comm, state, start_ticks


def read_process_uid(proc_dir):
    """Determine effective/real UID from /proc/<pid>/status, falling back to dir st_uid."""
    status_path = os.path.join(proc_dir, "status")
    try:
        for line in read_text(status_path).splitlines():
            if line.startswith("Uid:"):
                parts = line.split()
                if len(parts) >= 3:
                    return int(parts[1]), int(parts[2])
                if len(parts) >= 2:
                    uid = int(parts[1])
                    return uid, uid
    except (OSError, ValueError):
        pass
    st_uid = os.stat(proc_dir).st_uid
    return st_uid, st_uid


def read_exe_basename(proc_dir):
    """Best-effort executable basename from /proc/<pid>/exe."""
    try:
        exe = os.path.basename(os.readlink(os.path.join(proc_dir, "exe")))
        if exe.endswith(" (deleted)"):
            exe = exe[: -len(" (deleted)")]
        return exe
    except OSError:
        return ""


def read_cmdline_names(proc_dir):
    """Basenames of argv[0..1] from /proc/<pid>/cmdline so script helpers (e.g. python3 script.py) are identifiable."""
    try:
        raw = read_text(os.path.join(proc_dir, "cmdline"))
    except OSError:
        return []
    parts = [p for p in raw.split("\0") if p]
    names = []
    for item in parts[:3]:
        if item.startswith("-"):
            continue
        base = os.path.basename(item)
        if base:
            names.append(base.lower())
    return names


def parse_cgroup_service(text):
    """Extract leaf systemd service unit from /proc/<pid>/cgroup, ignoring user@UID.service."""
    for line in text.splitlines():
        parts = line.split(":", 2)
        if len(parts) != 3:
            continue
        subsys, cpath = parts[1], parts[2].strip()
        if subsys not in ("", "name=systemd"):
            continue
        for seg in reversed(cpath.split("/")):
            if not seg.endswith(".service"):
                continue
            if seg.startswith("user@") and seg[5:-8].isdigit():
                continue
            return seg
    return ""


def read_cgroup_service(proc_dir):
    """Best-effort systemd service unit name from /proc/<pid>/cgroup, or ''."""
    try:
        return parse_cgroup_service(read_text(os.path.join(proc_dir, "cgroup")))
    except OSError:
        return ""


def is_valid_unit_name(unit):
    """Return True iff unit matches the strict systemd .service regex and is not user@UID.service."""
    if not isinstance(unit, str) or not unit or not UNIT_NAME_RE.match(unit):
        return False
    if unit.startswith("user@") and unit[5:-8].isdigit():
        return False
    return True


def is_protected_unit(unit):
    """Return True when stopping this unit could interrupt the desktop session or core plumbing."""
    if not unit:
        return False
    low = str(unit).lower()
    base = low[:-len(".service")] if low.endswith(".service") else low
    if base in PROTECTED_EXES or base in PROTECTED_COMMS:
        return True
    for prefix in PROTECTED_UNIT_PREFIXES:
        if (
            base == prefix
            or base.startswith(prefix + "-")
            or base.startswith(prefix + "@")
            or base.startswith(prefix + ".")
            or base.startswith(prefix + "_")
        ):
            return True
    return False


def parse_target_spec(raw):
    """Parse 'PID:START_TICKS' into (pid, start_ticks) or raise ValueError."""
    pid_str, sep, ticks_str = str(raw).partition(":")
    if not sep:
        raise ValueError("missing separator")
    pid = int(pid_str)
    start_ticks = int(ticks_str)
    if pid <= 0 or start_ticks <= 0:
        raise ValueError("non-positive value")
    return pid, start_ticks


def validate_target(raw_spec, proc_root, my_uid, exclude_pids, seen_pids):
    """Validate one target string. Returns (valid_dict, None) or (None, skipped_dict)."""
    try:
        pid, expected_start = parse_target_spec(raw_spec)
    except ValueError:
        pid_hint = 0
        try:
            pid_hint = int(str(raw_spec).split(":", 1)[0])
        except ValueError:
            pid_hint = 0
        return None, {"pid": pid_hint, "reason": "invalid_target"}

    if pid in seen_pids:
        return None, {"pid": pid, "reason": "duplicate"}
    seen_pids.add(pid)

    if pid in RESERVED_PIDS:
        return None, {"pid": pid, "reason": "pid_1"}
    if pid in exclude_pids:
        return None, {"pid": pid, "reason": "self_pid"}

    proc_dir = os.path.join(proc_root, str(pid))
    try:
        ruid, euid = read_process_uid(proc_dir)
    except OSError:
        return None, {"pid": pid, "reason": "not_found"}

    if ruid == ROOT_UID or euid == ROOT_UID:
        return None, {"pid": pid, "reason": "root_process"}
    if ruid != my_uid or euid != my_uid:
        return None, {"pid": pid, "reason": "different_uid"}

    try:
        comm, state, actual_start = parse_stat(read_text(os.path.join(proc_dir, "stat")))
    except (OSError, ValueError, IndexError):
        return None, {"pid": pid, "reason": "not_found"}

    if state == "Z":
        return None, {"pid": pid, "reason": "not_found"}
    if actual_start != expected_start:
        return None, {"pid": pid, "reason": "pid_reused"}

    exe_base = read_exe_basename(proc_dir)
    cmd_names = read_cmdline_names(proc_dir)
    unit = read_cgroup_service(proc_dir)
    if (
        (exe_base and exe_base.lower() in PROTECTED_EXES)
        or (comm and comm.lower() in PROTECTED_COMMS)
        or any(name in PROTECTED_EXES for name in cmd_names)
        or is_protected_unit(unit)
    ):
        return None, {"pid": pid, "reason": "protected"}

    return {"pid": pid, "start_ticks": actual_start, "unit": unit}, None


def is_target_alive(proc_root, target):
    """Return True if the exact process (pid + start_ticks, non-zombie) still exists."""
    proc_dir = os.path.join(proc_root, str(target["pid"]))
    try:
        _, state, actual_start = parse_stat(read_text(os.path.join(proc_dir, "stat")))
    except (OSError, ValueError, IndexError):
        return False
    return state != "Z" and actual_start == target["start_ticks"]


def wait_for_exit(proc_root, targets, wait_ms):
    """Poll until all targets exit or wait_ms elapses. Returns list of still-alive PIDs."""
    if not targets:
        return []
    deadline = time.monotonic() + (max(0, wait_ms) / 1000.0)
    remaining = list(targets)
    while True:
        remaining = [t for t in remaining if is_target_alive(proc_root, t)]
        if not remaining or time.monotonic() >= deadline:
            break
        sleep_s = min(POLL_INTERVAL_MS / 1000.0, max(0.01, deadline - time.monotonic()))
        time.sleep(sleep_s)
    return [t["pid"] for t in remaining]


def _validate_all_targets(target_specs, proc_root, exclude_pids):
    if not os.path.isdir(proc_root):
        raise OSError("proc root unavailable: %s" % proc_root)
    my_uid = os.getuid()
    seen_pids = set()
    validated = []
    skipped = []
    for spec in target_specs:
        valid, skip = validate_target(spec, proc_root, my_uid, exclude_pids, seen_pids)
        if skip is not None:
            skipped.append(skip)
        else:
            validated.append(valid)
    units = {str(t["pid"]): t["unit"] for t in validated if t.get("unit")}
    return validated, skipped, units


def _classify_systemctl_error(stderr_text):
    low = (stderr_text or "").lower()
    if "permission" in low or "access denied" in low or "not permitted" in low or "interactive authentication" in low:
        return "permission_denied"
    return "systemctl_failed"


def _short_detail(text):
    for line in (text or "").splitlines():
        cleaned = line.strip()
        if cleaned:
            return cleaned[:160]
    return ""


def parse_systemd_duration_s(raw):
    """Parse systemctl TimeoutStopUSec value ('1min 30s', '500ms', raw usec, or 'infinity')."""
    text = (raw or "").strip().lower()
    if not text or text in ("n/a", "[not set]", "-"):
        return None
    if text == "infinity":
        return float("inf")
    if text.isdigit():
        return int(text) / 1_000_000.0
    total = 0.0
    matched = False
    for num_str, unit in DURATION_TOKEN_RE.findall(text):
        mult = DURATION_UNIT_SECONDS.get(unit.lower())
        if mult is None:
            return None
        total += float(num_str) * mult
        matched = True
    return total if matched else None


def parse_show_properties(text):
    """Parse 'Key=Value' lines from systemctl show output."""
    props = {}
    for line in (text or "").splitlines():
        if "=" not in line:
            continue
        key, val = line.split("=", 1)
        props[key.strip()] = val.strip()
    return props


def inspect_unit_state(unit):
    """Read-only systemctl --user show for one validated unit."""
    cmd = [SYSTEMCTL_CMD, SYSTEMCTL_USER_FLAG, SYSTEMCTL_SHOW_VERB, "-p", SYSTEMCTL_SHOW_PROPS, unit]
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=SYSTEMCTL_COMMAND_TIMEOUT_S, check=False)
    except subprocess.TimeoutExpired:
        return False, {}, "timed_out", ""
    except OSError:
        return False, {}, "systemctl_failed", ""
    if res.returncode != 0:
        return False, {}, _classify_systemctl_error(res.stderr), _short_detail(res.stderr)
    return True, parse_show_properties(res.stdout), "", ""


def classify_unit_stop_state(props):
    """Classify systemctl show properties into ('stopped'|'stopping'|'failed', meta)."""
    active = props.get("ActiveState", "")
    sub = props.get("SubState", "")
    result = props.get("Result", "")
    exit_raw = props.get("ExecMainStatus", "")
    meta = {
        "state": active,
        "sub_state": sub,
        "result": result,
        "exit_status": exit_raw,
    }
    if active == "inactive":
        return "stopped", meta
    if active == "failed":
        try:
            exit_code = int(exit_raw) if exit_raw != "" else None
        except ValueError:
            exit_code = None
        if result == "exit-code" and exit_code in CLEAN_STOP_EXIT_STATUSES:
            return "stopped", meta
        meta["reason"] = "unit_failed"
        return "failed", meta
    if active in ACTIVE_STOPPING_STATES:
        return "stopping", meta
    meta["reason"] = "systemctl_failed"
    return "failed", meta


def compute_stop_timeout_s(props_by_unit, wait_ms_explicit):
    """Compute effective stop timeout in seconds from systemd TimeoutStopUSec + margin, capped."""
    if wait_ms_explicit is not None:
        return max(0.0, min(MAX_STOP_UNIT_TIMEOUT_S, wait_ms_explicit / 1000.0))
    durations = []
    for props in props_by_unit.values():
        parsed = parse_systemd_duration_s(props.get("TimeoutStopUSec", ""))
        if parsed is None:
            continue
        if parsed == float("inf"):
            return MAX_STOP_UNIT_TIMEOUT_S
        durations.append(parsed)
    base = max(durations) if durations else DEFAULT_STOP_UNIT_TIMEOUT_S
    return min(MAX_STOP_UNIT_TIMEOUT_S, base + STOP_UNIT_TIMEOUT_MARGIN_S)


def inspect_units(units):
    """Inspect a list of units once and partition into stopped, stopping, failed."""
    stopped_units = []
    stopping_units = []
    failed_units = []
    props_by_unit = {}
    for unit in units:
        ok, props, err_reason, detail = inspect_unit_state(unit)
        if not ok:
            entry = {"unit": unit, "reason": err_reason}
            if detail:
                entry["detail"] = detail
            failed_units.append(entry)
            continue
        props_by_unit[unit] = props
        kind, meta = classify_unit_stop_state(props)
        if kind == "stopped":
            stopped_units.append(unit)
        elif kind == "stopping":
            stopping_units.append({
                "unit": unit,
                "state": meta["state"],
                "sub_state": meta["sub_state"],
            })
        else:
            failed_units.append({
                "unit": unit,
                "reason": meta["reason"],
                "state": meta["state"],
                "sub_state": meta["sub_state"],
                "result": meta["result"],
                "exit_status": meta["exit_status"],
            })
    return stopped_units, stopping_units, failed_units, props_by_unit


def validate_unit_list(units, derived_units=None):
    """Validate and deduplicate unit names, rejecting invalid, protected, or unverified units."""
    approved = []
    seen = set()
    failed_units = []
    for unit in units:
        if unit in seen:
            continue
        seen.add(unit)
        if not is_valid_unit_name(unit):
            failed_units.append({"unit": unit, "reason": "invalid_unit"})
        elif is_protected_unit(unit):
            failed_units.append({"unit": unit, "reason": "protected"})
        elif derived_units is not None and unit not in derived_units:
            failed_units.append({"unit": unit, "reason": "unverified_unit"})
        else:
            approved.append(unit)
    return approved, failed_units


def _unit_result_envelope(skipped, units, stopped_units=None, stopping_units=None, failed_units=None, started_units=None, stop_timeout_ms=None):
    out = {
        "signalled": [],
        "skipped": skipped,
        "alive_after": [],
        "units": units,
        "stopped_units": stopped_units or [],
        "stopping_units": stopping_units or [],
        "failed_units": failed_units or [],
    }
    if started_units is not None:
        out["started_units"] = started_units
    if stop_timeout_ms is not None:
        out["stop_timeout_ms"] = stop_timeout_ms
    return out


def run_stop_units(target_specs, stop_units, wait_ms_explicit, poll_ms, no_wait, dry_run, proc_root, exclude_pids):
    """Stop validated user systemd units via --no-block and inspect/poll until stopped or timed out."""
    validated, skipped, units = _validate_all_targets(target_specs, proc_root, exclude_pids)
    derived_units = {t["unit"] for t in validated if t.get("unit") and is_valid_unit_name(t["unit"])}
    approved, failed_units = validate_unit_list(stop_units, derived_units=derived_units)

    if not approved:
        return _unit_result_envelope(skipped, units, failed_units=failed_units)

    if dry_run:
        return _unit_result_envelope(skipped, units, stopped_units=approved, failed_units=failed_units)

    cmd = [SYSTEMCTL_CMD, SYSTEMCTL_USER_FLAG, SYSTEMCTL_STOP_VERB, SYSTEMCTL_NO_BLOCK_FLAG] + approved
    try:
        proc_res = subprocess.run(cmd, capture_output=True, text=True, timeout=SYSTEMCTL_COMMAND_TIMEOUT_S, check=False)
    except subprocess.TimeoutExpired:
        for unit in approved:
            failed_units.append({"unit": unit, "reason": "timed_out"})
        return _unit_result_envelope(skipped, units, failed_units=failed_units)
    except OSError:
        for unit in approved:
            failed_units.append({"unit": unit, "reason": "systemctl_failed"})
        return _unit_result_envelope(skipped, units, failed_units=failed_units)

    if proc_res.returncode != 0:
        reason = _classify_systemctl_error(proc_res.stderr)
        detail = _short_detail(proc_res.stderr)
        for unit in approved:
            entry = {"unit": unit, "reason": reason}
            if detail:
                entry["detail"] = detail
            failed_units.append(entry)
        return _unit_result_envelope(skipped, units, failed_units=failed_units)

    stopped_units, stopping_units, inspect_failed, props_by_unit = inspect_units(approved)
    failed_units.extend(inspect_failed)
    timeout_s = compute_stop_timeout_s(props_by_unit, wait_ms_explicit)
    stop_timeout_ms = int(round(timeout_s * 1000))

    if no_wait or not stopping_units:
        return _unit_result_envelope(
            skipped, units,
            stopped_units=stopped_units,
            stopping_units=stopping_units,
            failed_units=failed_units,
            stop_timeout_ms=stop_timeout_ms,
        )

    deadline = time.monotonic() + timeout_s
    poll_s = max(MIN_POLL_INTERVAL_MS, min(MAX_POLL_INTERVAL_MS, poll_ms)) / 1000.0
    pending = list(stopping_units)
    while pending and time.monotonic() < deadline:
        sleep_s = min(poll_s, max(0.01, deadline - time.monotonic()))
        time.sleep(sleep_s)
        cur_stopped, pending, cur_failed, more_props = inspect_units([item["unit"] for item in pending])
        stopped_units.extend(cur_stopped)
        failed_units.extend(cur_failed)
        props_by_unit.update(more_props)

    for item in pending:
        failed_units.append({
            "unit": item["unit"],
            "reason": "timed_out",
            "state": item.get("state", ""),
            "sub_state": item.get("sub_state", ""),
        })

    return _unit_result_envelope(
        skipped, units,
        stopped_units=stopped_units,
        stopping_units=[],
        failed_units=failed_units,
        stop_timeout_ms=stop_timeout_ms,
    )


def run_check_units(check_units):
    """Read-only unit status check for async UI polling."""
    approved, failed_units = validate_unit_list(check_units)
    if not approved:
        return _unit_result_envelope([], {}, failed_units=failed_units)
    stopped_units, stopping_units, inspect_failed, props_by_unit = inspect_units(approved)
    failed_units.extend(inspect_failed)
    timeout_s = compute_stop_timeout_s(props_by_unit, None)
    return _unit_result_envelope(
        [], {},
        stopped_units=stopped_units,
        stopping_units=stopping_units,
        failed_units=failed_units,
        stop_timeout_ms=int(round(timeout_s * 1000)),
    )


def run_start_units(start_units, wait_ms_explicit, dry_run):
    """Start validated non-protected user systemd units."""
    approved, failed_units = validate_unit_list(start_units)
    if not approved:
        return _unit_result_envelope([], {}, failed_units=failed_units, started_units=[])
    if dry_run:
        return _unit_result_envelope([], {}, failed_units=failed_units, started_units=approved)

    timeout_s = DEFAULT_START_UNIT_TIMEOUT_S if wait_ms_explicit is None else max(1.0, min(MAX_STOP_UNIT_TIMEOUT_S, wait_ms_explicit / 1000.0))
    cmd = [SYSTEMCTL_CMD, SYSTEMCTL_USER_FLAG, SYSTEMCTL_START_VERB] + approved
    try:
        proc_res = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_s, check=False)
    except subprocess.TimeoutExpired:
        for unit in approved:
            failed_units.append({"unit": unit, "reason": "timed_out"})
        return _unit_result_envelope([], {}, failed_units=failed_units, started_units=[])
    except OSError:
        for unit in approved:
            failed_units.append({"unit": unit, "reason": "systemctl_failed"})
        return _unit_result_envelope([], {}, failed_units=failed_units, started_units=[])

    if proc_res.returncode != 0:
        reason = _classify_systemctl_error(proc_res.stderr)
        detail = _short_detail(proc_res.stderr)
        for unit in approved:
            entry = {"unit": unit, "reason": reason}
            if detail:
                entry["detail"] = detail
            failed_units.append(entry)
        return _unit_result_envelope([], {}, failed_units=failed_units, started_units=[])

    return _unit_result_envelope([], {}, failed_units=failed_units, started_units=approved)


def run_terminate(target_specs, sig, wait_ms, wait_ms_explicit, poll_ms, no_wait, dry_run, proc_root, exclude_pids, stop_units=None, check_units=None, start_units=None):
    """Validate targets, optionally signal them or control/inspect user service units."""
    if check_units:
        return run_check_units(check_units)
    if start_units:
        return run_start_units(start_units, wait_ms_explicit, dry_run)
    if stop_units:
        return run_stop_units(target_specs, stop_units, wait_ms_explicit, poll_ms, no_wait, dry_run, proc_root, exclude_pids)

    validated, skipped, units = _validate_all_targets(target_specs, proc_root, exclude_pids)

    if dry_run:
        return {
            "signalled": [t["pid"] for t in validated],
            "skipped": skipped,
            "alive_after": [],
            "units": units,
        }

    signalled_targets = []
    for target in validated:
        pid = target["pid"]
        try:
            os.kill(pid, sig)
            signalled_targets.append(target)
        except ProcessLookupError:
            skipped.append({"pid": pid, "reason": "not_found"})
        except PermissionError:
            skipped.append({"pid": pid, "reason": "permission_denied"})

    alive_after = wait_for_exit(proc_root, signalled_targets, wait_ms)
    return {
        "signalled": [t["pid"] for t in signalled_targets],
        "skipped": skipped,
        "alive_after": alive_after,
        "units": units,
    }


def parse_args(argv):
    target_specs = []
    stop_units = []
    check_units = []
    start_units = []
    signal_name = "TERM"
    wait_ms_explicit = None
    poll_ms = STOP_UNIT_POLL_INTERVAL_MS
    no_wait = False
    dry_run = False
    proc_root = "/proc"
    exclude_pids = {os.getpid()}
    max_wait_limit = int(MAX_STOP_UNIT_TIMEOUT_S * 1000)

    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg in ("-h", "--help"):
            print(__doc__.strip())
            return None, 0
        elif arg == "--dry-run":
            dry_run = True
        elif arg == "--no-wait":
            no_wait = True
        elif arg == "--target" and i + 1 < len(argv):
            i += 1
            target_specs.append(argv[i])
        elif arg in ("--stop-unit", "--check-unit", "--start-unit") and i + 1 < len(argv):
            i += 1
            unit = argv[i]
            if not is_valid_unit_name(unit):
                sys.stderr.write("usage-terminate: invalid %s %s\n" % (arg, unit))
                return None, 2
            if arg == "--stop-unit":
                stop_units.append(unit)
            elif arg == "--check-unit":
                check_units.append(unit)
            else:
                start_units.append(unit)
        elif arg == "--signal" and i + 1 < len(argv):
            i += 1
            signal_name = argv[i].upper()
            if signal_name not in ALLOWED_SIGNALS:
                sys.stderr.write("usage-terminate: unsupported signal %s\n" % argv[i])
                return None, 2
        elif arg == "--wait-ms" and i + 1 < len(argv):
            i += 1
            try:
                wait_ms_explicit = max(0, min(max_wait_limit, int(argv[i])))
            except ValueError:
                sys.stderr.write("usage-terminate: invalid --wait-ms %s\n" % argv[i])
                return None, 2
        elif arg == "--poll-ms" and i + 1 < len(argv):
            i += 1
            try:
                poll_ms = max(MIN_POLL_INTERVAL_MS, min(MAX_POLL_INTERVAL_MS, int(argv[i])))
            except ValueError:
                sys.stderr.write("usage-terminate: invalid --poll-ms %s\n" % argv[i])
                return None, 2
        elif arg == "--proc-root" and i + 1 < len(argv):
            i += 1
            proc_root = argv[i]
        elif arg == "--exclude-pid" and i + 1 < len(argv):
            i += 1
            try:
                exclude_pids.add(int(argv[i]))
            except ValueError:
                sys.stderr.write("usage-terminate: invalid --exclude-pid %s\n" % argv[i])
                return None, 2
        else:
            sys.stderr.write("usage-terminate: unknown or incomplete argument %s\n" % arg)
            return None, 2
        i += 1

    active_unit_modes = sum(1 for lst in (stop_units, check_units, start_units) if lst)
    if active_unit_modes > 1:
        sys.stderr.write("usage-terminate: --stop-unit, --check-unit, and --start-unit are mutually exclusive\n")
        return None, 2

    if not check_units and not start_units and not target_specs:
        sys.stderr.write("usage-terminate: at least one --target PID:START_TICKS is required\n")
        return None, 2

    sig = ALLOWED_SIGNALS[signal_name]
    if wait_ms_explicit is None:
        wait_ms = 0 if dry_run else (DEFAULT_KILL_WAIT_MS if sig == signal.SIGKILL else DEFAULT_TERM_WAIT_MS)
    else:
        wait_ms = min(MAX_WAIT_MS, wait_ms_explicit) if not stop_units else wait_ms_explicit

    return {
        "target_specs": target_specs,
        "stop_units": stop_units,
        "check_units": check_units,
        "start_units": start_units,
        "sig": sig,
        "wait_ms": wait_ms,
        "wait_ms_explicit": wait_ms_explicit,
        "poll_ms": poll_ms,
        "no_wait": no_wait,
        "dry_run": dry_run,
        "proc_root": proc_root,
        "exclude_pids": exclude_pids,
    }, 0


def main(argv):
    opts, rc = parse_args(argv)
    if opts is None:
        return rc
    try:
        result = run_terminate(**opts)
    except OSError as exc:
        sys.stderr.write("usage-terminate: %s\n" % exc)
        return 1
    sys.stdout.write(json.dumps(result, separators=(",", ":")))
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
