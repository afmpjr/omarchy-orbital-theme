#!/usr/bin/env bash
# omarchy-doctor-view — Runs the doctor inspection and offers an interactive menu for AI diagnosis
#
# Language: English by default; ORBITAL_LANG=pt* switches to Portuguese.
# ORBITAL_TTY overrides the terminal device (default /dev/tty); it exists so the
# tests can capture the prompts without a controlling terminal.
set -uo pipefail

# ------------------------------------------------------------------------------
# Messages (every user-facing string lives in this block)
# ------------------------------------------------------------------------------
lang="${ORBITAL_LANG:-en}"
if [[ "${lang,,}" =~ ^pt ]]; then
  MSG_PROMPT="[d] Diagnosticar com IA"
  MSG_PROMPT_CLOSE="[q/Enter] Fechar... "
  MSG_LAUNCHING="Iniciando diagnóstico com IA..."
else
  MSG_PROMPT="[d] Diagnose with AI"
  MSG_PROMPT_CLOSE="[q/Enter] Close... "
  MSG_LAUNCHING="Launching AI diagnosis..."
fi

tty_dev="${ORBITAL_TTY:-/dev/tty}"

cmd="${*:-scan --full}"

# 1. Run the requested omarchy-doctor command
# shellcheck disable=SC2086  # word splitting of the command line is intended
omarchy-doctor $cmd
exit_code=$?

# If the user cancelled with SIGINT (Ctrl+C), pass 130 on
if (( exit_code == 130 )); then
  exit 130
fi

# 2. Show the interactive prompt on the terminal
printf '\n\033[36m● \033[1m%s\033[0m | %s' "$MSG_PROMPT" "$MSG_PROMPT_CLOSE" >>"$tty_dev"

# 3. Read one key
read -rsn 1 key <"$tty_dev" || key=""

if [[ "$key" == "d" || "$key" == "D" ]]; then
  printf 'd\n%s\n' "$MSG_LAUNCHING" >>"$tty_dev"
  exec omarchy-agent-doctor --inline
fi

echo >>"$tty_dev"
# Return 130 to signal a clean finish to the floating terminal wrapper
exit 130
