#!/usr/bin/env bash
# ==============================================================================
# sanitize-station.sh — Safe clean-up of the Omarchy / Orbital workstation
# ==============================================================================
# Runs the safe omarchy-doctor clean-ups with --yes (keeping docker_volumes),
# prunes the Docker build cache and unused images, restarts containers that
# piled up zombie (<defunct>) processes, and refreshes the orbital.doctor
# widget data.
#
# Language: English by default; ORBITAL_LANG=pt* switches to Portuguese.
# ==============================================================================
set -uo pipefail

# ------------------------------------------------------------------------------
# Messages (every user-facing string lives in this block)
# ------------------------------------------------------------------------------
lang="${ORBITAL_LANG:-en}"
if [[ "${lang,,}" =~ ^pt ]]; then
  MSG_START_TITLE="Limpeza em andamento"
  MSG_START_BODY="Limpando caches, removendo imagens Docker sem uso e reiniciando processos..."
  MSG_DONE_TITLE="Limpeza concluída"
  MSG_DONE_BODY_FMT="Estação limpa com sucesso. Espaço livre na partição /: %s."
else
  MSG_START_TITLE="Clean-up in progress"
  MSG_START_BODY="Clearing caches, removing unused Docker images and restarting stuck processes..."
  MSG_DONE_TITLE="Clean-up finished"
  MSG_DONE_BODY_FMT="Workstation cleaned. Free space on the / partition: %s."
fi

export PATH="/usr/share/omarchy/bin:$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

notify_user() {
  local title="$1"
  local msg="$2"
  if command -v notify-send >/dev/null 2>&1; then
    notify-send -a "Omarchy Doctor" -i "emblem-system-symbolic" "$title" "$msg" 2>/dev/null || true
  fi
}

notify_user "$MSG_START_TITLE" "$MSG_START_BODY"

# 1. Restart containers that piled up zombie processes
if command -v docker >/dev/null 2>&1 && [[ -S /var/run/docker.sock ]]; then
  docker restart alfred-assistant tts-gateway >/dev/null 2>&1 || true
fi

# 2. Run the safe clean-ups through omarchy-doctor
SAFE_ACTIONS=(
  "pacman_cache"
  "user_cache"
  "coredumps"
  "systemd_journal"
  "old_logs"
  "docker_cache"
)

for action in "${SAFE_ACTIONS[@]}"; do
  omarchy-doctor fix --only "${action}" --apply --yes >/dev/null 2>&1 || true
done

# 3. Prune heavy build caches and images without a container
if command -v docker >/dev/null 2>&1 && [[ -S /var/run/docker.sock ]]; then
  docker builder prune -a -f >/dev/null 2>&1 || true
  docker image prune -a -f >/dev/null 2>&1 || true
fi

# 4. Remove temporary caches of build tools
rm -rf "$HOME/.cache/pip" "$HOME/.cache/debuginfod_client" 2>/dev/null || true
if [[ -d "$HOME/.cache/yay" ]]; then
  find "$HOME/.cache/yay" -mindepth 1 -maxdepth 2 -type f -name '*.pkg.tar.*' -mtime +7 -delete 2>/dev/null || true
fi

# 5. Clear the failure record of the user's failed services
systemctl --user reset-failed >/dev/null 2>&1 || true

# 6. Refresh the doctor state
systemctl --user restart omarchy-doctor >/dev/null 2>&1 || true
omarchy-doctor scan --json >/dev/null 2>&1 || true

DISK_AVAIL=$(df -h / | awk 'NR==2 {print $4}')
# shellcheck disable=SC2059  # the format string comes from the message block above
notify_user "$MSG_DONE_TITLE" "$(printf "$MSG_DONE_BODY_FMT" "$DISK_AVAIL")"
