#!/usr/bin/env bash
# Fail when a script is recorded as 100644 in the git index.
#
# With core.fileMode=false git never notices chmod, so a new script silently
# lands as 100644 and breaks on a fresh clone ("Permission denied"). The rule is
# generic, so a new script cannot slip past a hand-kept list:
#   - every tracked file whose first two bytes are "#!" must be 100755, and
#   - every tracked file matching EXECUTABLE_GLOBS must be 100755.
# Files that are only ever sourced (no shebang, never run) go in SOURCED_ONLY.
#
# Usage: scripts/check-git-modes.sh [repo-dir]
# Honours GIT_INDEX_FILE, so a test can run it against a modified copy of the index.
set -euo pipefail

REPO="${1:-$(cd "$(dirname "$0")/.." && pwd)}"

# case-style globs ('*' also crosses '/')
EXECUTABLE_GLOBS=(
  'scripts/*.sh' 'scripts/*.py' 'scripts/verify-*' 'scripts/visual-*'
  'bin/*' 'plugins/*.py' 'plugins/*.sh' '*/orbital-workspace-swap' 'orbital-workspace-swap'
)
# Libraries sourced by other scripts: matched by a glob, but not meant to be executed.
SOURCED_ONLY=(
  'plugins/orbital.lockscreen/plymouth/common.sh'
)

if ! git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  echo "skip - $REPO is not a git checkout, nothing to check"
  exit 0
fi

matches_glob() {
  local path="$1" glob
  for glob in "${EXECUTABLE_GLOBS[@]}"; do
    # shellcheck disable=SC2254  # the glob must stay unquoted to act as a pattern
    case "$path" in $glob) return 0 ;; esac
  done
  return 1
}

is_sourced_only() {
  local path="$1" entry
  for entry in "${SOURCED_ONLY[@]}"; do [[ $path == "$entry" ]] && return 0; done
  return 1
}

offenders=()
while IFS=$'\t' read -r meta path; do
  read -r mode sha _ <<<"$meta"
  [[ $mode == 100644 ]] || continue          # 100755 is fine; symlinks and gitlinks are not scripts
  is_sourced_only "$path" && continue
  reason=""
  if matches_glob "$path"; then reason="matches an executable path pattern"; fi
  first_two="$(head -c2 < <(git -C "$REPO" cat-file blob "$sha") | tr -d '\0')"
  if [[ $first_two == '#!' ]]; then reason="starts with a #! shebang"; fi
  [[ -z $reason ]] || offenders+=("$path ($reason)")
done < <(git -C "$REPO" ls-files -s)

if ((${#offenders[@]})); then
  echo "FAIL - ${#offenders[@]} script(s) are 100644 in the git index but must be 100755:"
  printf '  %s\n' "${offenders[@]}"
  echo "Fix with: git update-index --chmod=+x -- <path>   (and chmod +x on disk)"
  exit 1
fi
echo "ok   - every script is 100755 in the git index"
