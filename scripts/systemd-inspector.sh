#!/usr/bin/env bash
# ==============================================================================
# systemd-inspector.sh — Lists failed background services and can clear the
# failure record (systemd "reset-failed") after asking.
#
# Language: English by default; ORBITAL_LANG=pt* switches to Portuguese.
# ==============================================================================
set -uo pipefail

# ------------------------------------------------------------------------------
# Messages (every user-facing string lives in this block)
# ------------------------------------------------------------------------------
lang="${ORBITAL_LANG:-en}"
if [[ "${lang,,}" =~ ^pt ]]; then
  MSG_TITLE="SERVIÇOS EM SEGUNDO PLANO COM FALHA (systemd)"
  MSG_SYSTEM_HEADER="--- [1/2] Serviços do sistema com falha ---"
  MSG_USER_HEADER="--- [2/2] Serviços do seu usuário com falha ---"
  MSG_OPTIONS_TITLE="Opções:"
  MSG_OPTION_RESET="  Pressione r para limpar o registro de falhas (systemd reset-failed)"
  MSG_OPTION_CLOSE="  Qualquer outra tecla fecha sem alterar nada"
  MSG_PROMPT="Sua escolha: "
  MSG_CLEARING_USER="Limpando o registro de falhas dos serviços do usuário..."
  MSG_CLEARING_SYSTEM="Limpando o registro de falhas dos serviços do sistema (pede a senha de sudo)..."
  MSG_REFRESHING="Atualizando o painel do Doctor..."
  MSG_DONE="Pronto! O registro de falhas foi limpo e o painel do Doctor foi atualizado."
else
  MSG_TITLE="FAILED BACKGROUND SERVICES (systemd)"
  MSG_SYSTEM_HEADER="--- [1/2] Failed system services ---"
  MSG_USER_HEADER="--- [2/2] Failed services of your user account ---"
  MSG_OPTIONS_TITLE="Options:"
  MSG_OPTION_RESET="  Press r to clear the failure record (systemd reset-failed)"
  MSG_OPTION_CLOSE="  Press any other key to close without changing anything"
  MSG_PROMPT="Your choice: "
  MSG_CLEARING_USER="Clearing the failure record of your user services..."
  MSG_CLEARING_SYSTEM="Clearing the failure record of system services (asks for your sudo password)..."
  MSG_REFRESHING="Refreshing the Doctor panel..."
  MSG_DONE="Done! The failure record was cleared and the Doctor panel is up to date."
fi

# ------------------------------------------------------------------------------
echo "======================================================================"
echo "               ${MSG_TITLE}"
echo "======================================================================"
echo ""

echo "${MSG_SYSTEM_HEADER}"
systemctl --failed --no-pager || true
echo ""

echo "${MSG_USER_HEADER}"
systemctl --user --failed --no-pager || true
echo ""

echo "======================================================================"
echo "${MSG_OPTIONS_TITLE}"
echo "${MSG_OPTION_RESET}"
echo "${MSG_OPTION_CLOSE}"
echo "======================================================================"
read -n 1 -r -p "${MSG_PROMPT}" key
echo ""

if [[ "$key" == "r" || "$key" == "R" ]]; then
  echo ""
  echo "${MSG_CLEARING_USER}"
  systemctl --user reset-failed || true

  echo "${MSG_CLEARING_SYSTEM}"
  sudo systemctl reset-failed || true

  echo "${MSG_REFRESHING}"
  systemctl --user restart omarchy-doctor >/dev/null 2>&1 || true
  omarchy-doctor scan --json >/dev/null 2>&1 || true

  echo ""
  echo "${MSG_DONE}"
  sleep 1.5
fi
