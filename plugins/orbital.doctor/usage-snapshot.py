#!/usr/bin/env python3
"""usage-snapshot.py - one-shot, read-only snapshot of what is using memory and CPU.

Collector for the Doctor usage panel (design/doctor-usage-panel.md, section 9).
Python 3 standard library only, no root, prints exactly one JSON object on stdout.

Usage:
  usage-snapshot.py            RSS only (cheap, about 18 ms on a typical desktop)
  usage-snapshot.py --pss      also reads PSS and SwapPss from smaps_rollup (about 280 ms)
  usage-snapshot.py --zram     system numbers only (memory, compressed memory, CPU), no processes
  --proc-root DIR / --sys-root DIR   read another /proc or /sys tree (fixtures in tests)

Fields (all sizes in bytes):
  schema_version, taken_at_ms, ticks_per_second, cores, pss_sampled,
  memory{total, available}, zram{mem_used_total, orig_data_size}, cpu{busy_ticks, total_ticks},
  processes[{pid, start_ticks, exe, comm, role|null, pss|null, swap_pss|null, rss, cpu_ticks, estimated}],
  errors[]

`pss`, `swap_pss` and `role` are null when they were not sampled (RSS-only run; the model carries the
last known value per process); `pss` is also null when it could not be read. `estimated` is true when
`pss` is null. CPU is never turned into a percentage here: the model diffs two snapshots.
Kernel threads (no executable, no resident memory) are skipped: they fall into "System".
"""
import json
import os
import sys
import time

SCHEMA_VERSION = 1
ROLE_PATTERN_CHARS = "abcdefghijklmnopqrstuvwxyz0123456789-"
ROLE_MAX_LENGTH = 24
COMM_MAX_LENGTH = 15  # the kernel truncates /proc/<pid>/comm to 15 characters


class Roots:
    def __init__(self, proc_root, sys_root):
        self.proc = proc_root
        self.sys = sys_root


def read_text(path):
    # Raw os.open/os.read: about twice as fast as open() for the hundreds of tiny /proc files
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


def read_meminfo(roots, errors):
    """MemTotal and MemAvailable in bytes, or None when unreadable."""
    values = {}
    try:
        for line in read_text(os.path.join(roots.proc, "meminfo")).splitlines():
            name, _, rest = line.partition(":")
            if name in ("MemTotal", "MemAvailable"):
                values[name] = int(rest.split()[0]) * 1024
    except (OSError, ValueError, IndexError):
        errors.append("meminfo unreadable")
        return None
    if "MemTotal" not in values or "MemAvailable" not in values:
        errors.append("meminfo incomplete")
        return None
    return {"total": values["MemTotal"], "available": values["MemAvailable"]}


def read_zram(roots, errors):
    """Sum over every zram device: real RAM cost (mem_used_total) and data held (orig_data_size)."""
    block_dir = os.path.join(roots.sys, "block")
    mem_used = 0
    orig = 0
    try:
        names = sorted(n for n in os.listdir(block_dir) if n.startswith("zram"))
    except OSError:
        return {"mem_used_total": 0, "orig_data_size": 0}
    for name in names:
        try:
            columns = read_text(os.path.join(block_dir, name, "mm_stat")).split()
            orig += int(columns[0])
            mem_used += int(columns[2])
        except (OSError, ValueError, IndexError):
            errors.append("zram %s unreadable" % name)
    return {"mem_used_total": mem_used, "orig_data_size": orig}


def read_cpu(roots, errors):
    """Busy and total jiffies of the whole computer from the first line of /proc/stat, plus core count."""
    try:
        lines = read_text(os.path.join(roots.proc, "stat")).splitlines()
        fields = [int(v) for v in lines[0].split()[1:9]]
        total = sum(fields)
        idle = fields[3] + (fields[4] if len(fields) > 4 else 0)
        cores = sum(1 for line in lines if line.startswith("cpu") and line[3:4].isdigit())
        return {"busy_ticks": max(0, total - idle), "total_ticks": total}, max(1, cores)
    except (OSError, ValueError, IndexError):
        errors.append("cpu counters unreadable")
        return {"busy_ticks": 0, "total_ticks": 0}, max(1, os.cpu_count() or 1)


def parse_stat(text):
    """(comm, cpu_ticks, start_ticks) from /proc/<pid>/stat. The name sits in parentheses and may
    itself contain spaces or parentheses, so split on the last closing one."""
    close = text.rfind(")")
    open_ = text.find("(")
    comm = text[open_ + 1:close]
    rest = text[close + 2:].split()
    utime, stime, start = int(rest[11]), int(rest[12]), int(rest[19])
    return comm, utime + stime, start


def read_rollup(path):
    """(pss, swap_pss) in bytes from smaps_rollup; None for a value that is missing."""
    pss = None
    swap = None
    for line in read_text(path).splitlines():
        if line.startswith("Pss:"):
            pss = int(line.split()[1]) * 1024
        elif line.startswith("SwapPss:"):
            swap = int(line.split()[1]) * 1024
    return pss, swap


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


def role_from_cmdline(raw):
    """Chromium-style process role from the arguments (--type=renderer, gpu-process, ...), or ''."""
    args = [a for a in raw.split("\0") if a]
    role = ""
    sub = ""
    for arg in args:
        if arg.startswith("--type="):
            role = arg[len("--type="):]
        elif arg.startswith("--utility-sub-type="):
            sub = arg[len("--utility-sub-type="):]
    if role == "utility" and "network" in sub.lower():
        role = "network"
    role = role.lower()[:ROLE_MAX_LENGTH]
    if not role or any(c not in ROLE_PATTERN_CHARS for c in role):
        return ""
    return role


def full_name_from_cmdline(raw, comm):
    """The kernel cuts comm at 15 characters. When the first argument starts with it, that is the whole name."""
    first = raw.split("\0")[0]
    name = os.path.basename(first)
    if name.startswith(comm) and name and " " not in name:
        return name
    return ""


def read_process(roots, pid, want_pss, page_size):
    """One process record, or None for a kernel thread or a process that exited while being read."""
    base = os.path.join(roots.proc, pid)
    try:
        comm, cpu_ticks, start_ticks = parse_stat(read_text(os.path.join(base, "stat")))
        rss = int(read_text(os.path.join(base, "statm")).split()[1]) * page_size
    except (OSError, ValueError, IndexError):
        return None
    exe = ""
    try:
        exe = os.path.basename(os.readlink(os.path.join(base, "exe")))
        if exe.endswith(" (deleted)"):
            exe = exe[: -len(" (deleted)")]
    except OSError:
        exe = ""
    exe_known = bool(exe)
    if not exe:
        if rss == 0:
            return None  # kernel thread (or a zombie): nothing to attribute
        exe = comm  # another user's process: the executable link is private, the name is not
    # The role (and a better name for another user's process) comes from the command line, which
    # never changes for a process: it is read on the full (--pss) runs only and the model carries it.
    role = None
    if want_pss:
        role = ""
        try:
            cmdline = read_text(os.path.join(base, "cmdline"))
            role = role_from_cmdline(cmdline)
            if not exe_known and len(comm) >= COMM_MAX_LENGTH:
                exe = full_name_from_cmdline(cmdline, comm) or exe
        except OSError:
            pass
    pss = None
    swap_pss = None
    if want_pss:
        try:
            pss, swap_pss = read_rollup(os.path.join(base, "smaps_rollup"))
        except (OSError, ValueError, IndexError):
            pss, swap_pss = None, None
    try:
        pid_number = int(pid)
    except ValueError:
        return None
    unit = read_cgroup_service(base)
    return {
        "pid": pid_number,
        "start_ticks": start_ticks,
        "exe": exe,
        "comm": comm,
        "unit": unit,
        "role": role,
        "pss": pss,
        "swap_pss": swap_pss,
        "rss": rss,
        "cpu_ticks": cpu_ticks,
        "estimated": pss is None,
    }


def collect(roots, want_pss, want_processes):
    errors = []
    memory = read_meminfo(roots, errors)
    if memory is None:
        return None, errors
    cpu, cores = read_cpu(roots, errors)
    page_size = os.sysconf("SC_PAGE_SIZE") if hasattr(os, "sysconf") else 4096
    processes = []
    if want_processes:
        try:
            pids = [n for n in os.listdir(roots.proc) if n.isdigit()]
        except OSError:
            pids = []
            errors.append("process list unreadable")
        for pid in pids:
            record = read_process(roots, pid, want_pss, page_size)
            if record is not None:
                processes.append(record)
    snapshot = {
        "schema_version": SCHEMA_VERSION,
        "taken_at_ms": int(time.time() * 1000),
        "ticks_per_second": os.sysconf("SC_CLK_TCK") if hasattr(os, "sysconf") else 100,
        "cores": cores,
        "pss_sampled": bool(want_pss and want_processes),
        "memory": memory,
        "zram": read_zram(roots, errors),
        "cpu": cpu,
        "processes": processes,
        "errors": errors,
    }
    return snapshot, errors


def main(argv):
    want_pss = False
    want_processes = True
    proc_root = "/proc"
    sys_root = "/sys"
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--pss":
            want_pss = True
        elif arg == "--zram":
            want_processes = False
        elif arg == "--proc-root" and i + 1 < len(argv):
            i += 1
            proc_root = argv[i]
        elif arg == "--sys-root" and i + 1 < len(argv):
            i += 1
            sys_root = argv[i]
        elif arg in ("-h", "--help"):
            print(__doc__)
            return 0
        else:
            sys.stderr.write("usage-snapshot: unknown argument %s\n" % arg)
            return 2
        i += 1
    snapshot, errors = collect(Roots(proc_root, sys_root), want_pss, want_processes)
    if snapshot is None:
        sys.stderr.write("usage-snapshot: %s\n" % "; ".join(errors))
        return 1
    sys.stdout.write(json.dumps(snapshot, separators=(",", ":")))
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
