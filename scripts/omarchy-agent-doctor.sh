#!/usr/bin/env bash
# omarchy-agent-doctor — Diagnoses the system state via Omarchy Doctor
# Universal, decoupled architecture:
# 1. If 'ai-dispatch' is on PATH (corporate setup), dispatch through the AI pipeline with quota failover.
# 2. Otherwise (regular user / open distribution), call the system default agent (omarchy-agent).
#
# Language: English by default; ORBITAL_LANG=pt* switches to Portuguese.
# ORBITAL_TTY overrides the terminal device (default /dev/tty); it exists so the
# tests can capture the prompts without a controlling terminal.
set -euo pipefail

# ------------------------------------------------------------------------------
# Messages (every user-facing string lives in this block)
# ------------------------------------------------------------------------------
lang="${ORBITAL_LANG:-en}"
if [[ "${lang,,}" =~ ^pt ]]; then
  MSG_BANNER="[Omarchy Doctor] Diagnóstico com IA (via ai-dispatch)"
  MSG_DISPATCH_TITLE="[Danilo] Diagnóstico do Omarchy Doctor"
  MSG_DISPATCH_OK="● Diagnóstico concluído com sucesso."
  MSG_DISPATCH_FAIL_FMT="● A execução terminou sem sucesso (código %s)."
  MSG_PRESS_KEY="Pressione qualquer tecla para fechar..."
  MSG_NO_AGENT="[Omarchy Doctor] Nem 'ai-dispatch' nem 'omarchy-agent' foram encontrados no PATH."

  MSG_BRIEF_HEADING="# Diagnóstico de saúde da estação Omarchy — Doctor"
  MSG_BRIEF_CONTEXT="## Contexto e resultado do Doctor"
  MSG_BRIEF_NO_SCAN="Nenhum resultado direto. Analise os recursos da estação (disco, memória, Docker, serviços com falha)."
  IFS= read -r -d '' MSG_BRIEF_MISSION <<'TEXT' || true
## Missão para Danilo [SRE & Tooling]
1. Analisar os alertas e recursos apontados no resultado (ex: uso do disco /, volumes e imagens Docker órfãos, caches do pacman e do usuário, pressão de memória ou serviços com falha).
2. Explicar com clareza a causa de cada condição encontrada.
3. Apresentar um plano de ação seguro e objetivo, indicando os comandos recomendados para corrigir e limpar.
TEXT

  MSG_PROMPT_INTRO="Uma inspeção de saúde foi pedida pelo Omarchy Doctor nesta estação de trabalho."
  MSG_PROMPT_SCAN_HEADER="Resultado atual do Omarchy Doctor:"
  MSG_PROMPT_NO_SCAN="Sem resultado direto. Verifique a saúde do sistema com 'omarchy-doctor scan' ou inspecionando os recursos do sistema."
  IFS= read -r -d '' MSG_PROMPT_TASKS <<'TEXT' || true
Por favor:
1. Analise este relatório e identifique gargalos, recursos esgotados ou avisos de saúde (como uso do disco raiz, recursos Docker órfãos, caches do pacman e do usuário, serviços com falha ou pressão de memória).
2. Explique as causas de forma clara e objetiva.
3. Recomende ações seguras e específicas e ajude o usuário a executá-las (por exemplo 'omarchy-doctor fix --dry-run' ou limpezas aprovadas).
TEXT
else
  MSG_BANNER="[Omarchy Doctor] AI diagnosis (via ai-dispatch)"
  MSG_DISPATCH_TITLE="[Danilo] Omarchy Doctor diagnosis"
  MSG_DISPATCH_OK="● Diagnosis finished successfully."
  MSG_DISPATCH_FAIL_FMT="● The run ended without success (exit code %s)."
  MSG_PRESS_KEY="Press any key to close..."
  MSG_NO_AGENT="[Omarchy Doctor] Neither 'ai-dispatch' nor 'omarchy-agent' was found in PATH."

  MSG_BRIEF_HEADING="# Omarchy workstation health diagnosis — Doctor"
  MSG_BRIEF_CONTEXT="## Context and Doctor scan result"
  MSG_BRIEF_NO_SCAN="No direct output. Check the workstation resources (disk, memory, Docker, failed services)."
  IFS= read -r -d '' MSG_BRIEF_MISSION <<'TEXT' || true
## Mission for Danilo [SRE & Tooling]
1. Analyse the alerts and resources reported in the scan (for example root disk usage, orphaned Docker volumes and images, pacman and user caches, memory pressure or failed services).
2. Explain clearly what causes each condition found.
3. Present a safe, objective action plan with the recommended commands to fix and clean up.
TEXT

  MSG_PROMPT_INTRO="A system health inspection was requested via Omarchy Doctor on this workstation."
  MSG_PROMPT_SCAN_HEADER="Current Omarchy Doctor scan details:"
  MSG_PROMPT_NO_SCAN="No direct scan output. Check system health using 'omarchy-doctor scan' or by inspecting system resources."
  IFS= read -r -d '' MSG_PROMPT_TASKS <<'TEXT' || true
Please:
1. Analyse this system report and identify any bottlenecks, exhausted resources or health warnings (such as root disk usage, orphaned Docker resources, pacman and user caches, failed services, or memory pressure).
2. Explain the root causes clearly and objectively.
3. Recommend specific, safe fixes and help the user run them (for example 'omarchy-doctor fix --dry-run' or approved clean-ups).
TEXT
fi

tty_dev="${ORBITAL_TTY:-/dev/tty}"

is_wait=false
if [[ "${1:-}" == "--wait" || "${1:-}" == "--inline" ]]; then
  is_wait=true
fi

# When started without an interactive terminal (e.g. from the QML panel), reopen in omarchy-launch-tui
if [[ "$is_wait" == false && ! -t 0 ]]; then
  exec omarchy-launch-tui --app-id=org.omarchy.doctor "$0" --wait
fi

# 1. Collect the doctor scan data
scan_output=""
if command -v omarchy-doctor >/dev/null 2>&1; then
  scan_output=$(omarchy-doctor scan --json 2>/dev/null || omarchy-doctor scan 2>/dev/null || true)
fi

if [[ -z "$scan_output" && -f "$HOME/.local/state/omarchy-doctor/state.json" ]]; then
  scan_output=$(cat "$HOME/.local/state/omarchy-doctor/state.json" 2>/dev/null || true)
fi

# 2. If the official ai-dispatch pipeline is present (corporate setup):
if command -v ai-dispatch >/dev/null 2>&1; then
  BRIEF_DIR="$HOME/ai-memory/jobs"
  mkdir -p "$BRIEF_DIR" 2>/dev/null || BRIEF_DIR="/tmp"
  TIMESTAMP=$(date +%Y%m%d-%H%M%S)
  BRIEF_FILE="$BRIEF_DIR/doctor-diagnosis-$TIMESTAMP.md"

  cat <<EOF > "$BRIEF_FILE"
${MSG_BRIEF_HEADING}

${MSG_BRIEF_CONTEXT}
\`\`\`json
${scan_output:-$MSG_BRIEF_NO_SCAN}
\`\`\`

${MSG_BRIEF_MISSION}
EOF

  echo -e "\033[1;36m================================================================================\033[0m"
  echo -e "\033[1;36m${MSG_BANNER}\033[0m"
  echo -e "\033[1;36m================================================================================\033[0m"

  set +e
  ai-dispatch --title "$MSG_DISPATCH_TITLE" --brief "$BRIEF_FILE" --wait
  dispatch_rc=$?
  set -e

  echo ""
  if [ $dispatch_rc -eq 0 ]; then
    echo -e "\033[32m${MSG_DISPATCH_OK}\033[0m"
  else
    # shellcheck disable=SC2059  # the format string comes from the message block above
    echo -e "\033[33m$(printf "$MSG_DISPATCH_FAIL_FMT" "$dispatch_rc")\033[0m"
  fi

  if [ -e "$tty_dev" ]; then
    echo ""
    read -rsn 1 -p "$MSG_PRESS_KEY" _ <"$tty_dev" || true
    echo ""
  elif [ -t 0 ]; then
    echo ""
    read -rsn 1 -p "$MSG_PRESS_KEY" _ || true
    echo ""
  fi
  exit $dispatch_rc
fi

# 3. Universal standalone fallback (any outside user with plain Omarchy):
prompt="${MSG_PROMPT_INTRO}

${MSG_PROMPT_SCAN_HEADER}
${scan_output:-$MSG_PROMPT_NO_SCAN}

${MSG_PROMPT_TASKS}"

if command -v omarchy-agent >/dev/null 2>&1; then
  exec omarchy-agent --inline --prompt "$prompt"
else
  echo -e "\033[31m${MSG_NO_AGENT}\033[0m" >&2
  exit 1
fi
