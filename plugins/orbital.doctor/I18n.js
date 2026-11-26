// plugins/orbital.doctor/I18n.js
// Pure, Qt-free internationalization module for omarchy-doctor.
// Canonical default language: English ('en').
// Localized language: Portuguese / Brazil ('pt').

// The only explicit opt-in for another language. LANG, LC_ALL, LC_MESSAGES and
// Qt.locale() are deliberately ignored: English is the default everywhere.
var LOCALE_OVERRIDE_ENV = "ORBITAL_LANG";

function detectLocale() {
  var lang = "";
  if (typeof Quickshell !== "undefined" && Quickshell.env) {
    lang = Quickshell.env(LOCALE_OVERRIDE_ENV) || "";
  } else if (typeof process !== "undefined" && process.env) {
    lang = process.env[LOCALE_OVERRIDE_ENV] || "";
  }
  return String(lang).toLowerCase().startsWith("pt") ? "pt" : "en";
}

var pt = {
  // Status badges
  "SYSTEM HEALTHY": "SISTEMA SAUDÁVEL",
  "ATTENTION NEEDED": "ATENÇÃO NECESSÁRIA",
  "CRITICAL CONDITION": "CONDIÇÃO CRÍTICA",
  "DATA STALE": "DADOS DESATUALIZADOS",
  "MONITOR DISCONNECTED": "MONITOR DESCONECTADO",

  // Bar tooltips & summaries
  "omarchy-doctor: Healthy System": "omarchy-doctor: Sistema Saudável",
  "omarchy-doctor: Inactive Monitor": "omarchy-doctor: Monitor Inativo",
  "omarchy-doctor: Data Stale": "omarchy-doctor: Dados Desatualizados",
  "omarchy-doctor: Attention (%s)": "omarchy-doctor: Atenção (%s)",
  "omarchy-doctor: CRITICAL (%s)": "omarchy-doctor: CRÍTICO (%s)",
  "Attention needed": "Atenção necessária",
  "Critical condition": "Condição crítica",
  "Disk at %s": "Disco em %s",
  "%d failed service": "%d serviço com falha",
  "%d failed services": "%d serviços com falha",

  // Sections & Headers
  "OMARCHY DOCTOR": "OMARCHY DOCTOR",
  "ATTENTION": "ATENÇÃO",
  "+%s more": "+%s mais",
  "RESOURCES": "RECURSOS",
  "Main disk": "Disco principal",
  "Memory": "Memória",
  "How busy the system is": "Quão ocupado o sistema está",
  "Disk waits": "Esperas do disco",
  "Processor waits": "Esperas do processador",
  "Memory waits": "Esperas da memória",
  "Compressed memory": "Memória comprimida",
  "Not in use": "Não está em uso",
  "RECENT AUTOMATIC ACTIONS": "AÇÕES AUTOMÁTICAS RECENTES",
  "No auto-cleanup needed. Resources within parameters.": "Nenhuma limpeza automática necessária. Tudo dentro do normal.",
  "Automatic maintenance": "Manutenção automática",
  "HEALTH CHECKS": "VERIFICAÇÕES DE SAÚDE",
  "Last check: %s · %s": "Última verificação: %s · %s",
  "Monitoring is running": "Monitoramento ativo",
  "Monitoring is stopped": "Monitoramento parado",

  // Tooltips (the only place technical names appear)
  "Share of the last 10 seconds that programs spent waiting for the disk. Technical name: I/O PSI.": "Parte dos últimos 10 segundos em que os programas ficaram esperando o disco. Nome técnico: I/O PSI.",
  "Share of the last 10 seconds that programs spent waiting for the processor. Technical name: CPU PSI.": "Parte dos últimos 10 segundos em que os programas ficaram esperando o processador. Nome técnico: CPU PSI.",
  "Share of the last 10 seconds that programs spent waiting for memory. Technical name: RAM PSI.": "Parte dos últimos 10 segundos em que os programas ficaram esperando memória. Nome técnico: RAM PSI.",
  "Memory squeezed to take less space, so more programs fit in RAM. Technical name: zRAM.": "Memória espremida para ocupar menos espaço, assim cabem mais programas na RAM. Nome técnico: zRAM.",
  "Background monitoring service is running (pid %s). Technical name: daemon.": "O serviço de monitoramento em segundo plano está ativo (pid %s). Nome técnico: daemon.",
  "Background monitoring service is not running. Technical name: daemon.": "O serviço de monitoramento em segundo plano não está rodando. Nome técnico: daemon.",
  "Programs that run in the background, such as network or sound. Technical name: systemd units.": "Programas que rodam em segundo plano, como rede ou som. Nome técnico: units do systemd.",
  "The disk's built-in self-check. Technical name: SMART.": "A autoverificação embutida no disco. Nome técnico: SMART.",
  "Removes caches, old logs and crash reports to free space.": "Remove caches, logs antigos e relatórios de falhas para liberar espaço.",
  "Shows what a full cleanup would remove, without deleting anything. Technical name: dry run.": "Mostra o que a limpeza completa removeria, sem apagar nada. Nome técnico: dry run.",
  "Opens an AI assistant with the current findings so it can explain what is wrong and suggest fixes.": "Abre um assistente de IA com os problemas atuais para ele explicar o que está errado e sugerir correções.",
  "Opens the full technical report.": "Abre o relatório técnico completo.",

  // Action Buttons
  "Full cleanup": "Limpeza completa",
  "Cleaning your computer in the background...": "Limpando o computador em segundo plano...",
  "Diagnose with AI": "Diagnosticar com IA",
  "Open report": "Abrir relatório",
  "Preview cleanup": "Prévia da limpeza",

  // Dismiss
  "Dismiss": "Dispensar",
  "Dismissing...": "Dispensando…",
  "%s removed · %s freed": "%s removidos · %s liberados",
  "Nothing to remove": "Nada a remover",
  "Dismiss timed out": "Tempo esgotado ao dispensar",
  "Dismiss failed": "Falha ao dispensar",
  "Dismiss failed: invalid response": "Falha ao dispensar: resposta inválida",
  "Dismiss needs administrator permission": "Dispensar requer permissão de administrador",
  "Clean": "Limpar",
  "Cleaning...": "Limpando…",
  "%s freed": "%s liberados",
  "Action timed out": "Tempo esgotado na ação",
  "Action failed": "Falha na ação",
  "Action failed: invalid response": "Falha na ação: resposta inválida",
  "Action needs administrator permission": "Ação requer permissão de administrador",
  "Show less": "Mostrar menos",
  "Show more": "Mostrar mais",
  "Show fewer": "Mostrar menos",
  "+%d more": "+%d mais",

  // Action labels (name the object)
  "Dismiss crash reports": "Dispensar relatórios de falhas",
  "Clean Docker": "Limpar Docker",
  "Clean update downloads": "Limpar downloads de atualizações",
  "Clean system logs": "Limpar logs do sistema",
  "Clean old log files": "Limpar arquivos de log antigos",
  "Clean user cache": "Limpar cache do usuário",

  // System services status
  "System services: all running": "Serviços do sistema: todos funcionando",
  "%d service failed: %s": "%d serviço com falha: %s",
  "%d services failed: %s": "%d serviços com falha: %s",
  "unknown service": "serviço desconhecido",
  "Click to see why it failed": "Clique para ver o motivo da falha",
  "Programs that run in the background, such as network or sound. Click to see which ones failed and why. Technical name: systemd units.": "Programas que rodam em segundo plano, como rede ou som. Clique para ver quais falharam e por quê. Nome técnico: units do systemd.",
  "Show failed services": "Mostrar serviços com falha",
  "See what is using memory": "Ver o que está usando memória",
  "Click to open the full disk report.": "Clique para abrir o relatório completo do disco.",

  // Disk health
  "Disks: %s": "Discos: %s",
  "Disk warning: %s": "Alerta de disco: %s",
  "WARNING: disk %s may be about to fail!": "ALERTA: o disco %s pode estar prestes a falhar!",
  "Disk health: needs permission (pending)": "Saúde do disco: requer permissão (pendente)",
  "Disk health: no disks found": "Saúde do disco: nenhum disco encontrado",
  "disk": "disco",

  // Collapsible section summaries
  "Disk %s": "Disco %s",
  "RAM %s": "RAM %s",
  "System busy": "Sistema ocupado",
  "System services ok": "Serviços do sistema ok",
  "%d service failed": "%d serviço com falha",
  "%d services failed": "%d serviços com falha",
  "%d disk ok": "%d disco ok",
  "%d disks ok": "%d discos ok",
  "%d disk alert": "%d disco em alerta",
  "%d disks alert": "%d discos em alerta",
  "Disk health n/a": "Saúde do disco n/d",
  "No actions": "Sem ações",
  "%d action · %s": "%d ação · %s",
  "%d actions · %s": "%d ações · %s",

  // Plain-language finding texts (see PLAIN_FINDINGS in DoctorModel.js)
  "Memory is almost full": "A memória está quase cheia",
  "Overflow memory on disk is %s full": "A memória de reserva no disco está %s cheia",
  "Overflow memory on disk is full": "A memória de reserva no disco está cheia",
  "Your computer is running low on memory": "Seu computador está com pouca memória",
  "Close programs you are not using, such as extra browser tabs.": "Feche programas que você não está usando, como abas extras do navegador.",
  "Programs are waiting for memory": "Programas estão esperando por memória",
  "Programs are waiting for the processor": "Programas estão esperando pelo processador",
  "Wait for running tasks to finish or close heavy programs.": "Espere as tarefas em andamento terminarem ou feche programas pesados.",
  "Programs are waiting for the disk": "Programas estão esperando pelo disco",
  "Wait for large copies or downloads to finish, or close heavy programs.": "Espere cópias ou downloads grandes terminarem, ou feche programas pesados.",
  "Your computer is working very hard": "Seu computador está trabalhando muito",
  "Old programs are still running in the background": "Programas antigos ainda estão rodando em segundo plano",
  "Close programs you are not using.": "Feche programas que você não está usando.",
  "Programs are stuck waiting for disk space": "Programas estão travados esperando espaço em disco",
  "Free up disk space with Full cleanup.": "Libere espaço em disco com a Limpeza completa.",
  "Docker has space you can free": "O Docker tem espaço que pode ser liberado",
  "Clean Docker to free disk space.": "Limpe o Docker para liberar espaço em disco.",
  "Space can be freed": "Dá para liberar espaço",
  "%s can be freed in %s": "Dá para liberar %s em %s",
  "Use Full cleanup to free this space safely.": "Use a Limpeza completa para liberar esse espaço com segurança.",
  "Some cleanup spots could not be checked": "Alguns locais de limpeza não puderam ser verificados",
  "Open the report to see which ones.": "Abra o relatório para ver quais.",
  "Some programs crashed recently": "Alguns programas travaram recentemente",
  "Old program crash reports take up space. Dismiss them once you have looked at them.": "Relatórios antigos de falhas ocupam espaço. Dispense-os depois de conferir.",
  "The disk is almost full": "O disco está quase cheio",
  "Delete files you no longer need, or use Full cleanup.": "Apague arquivos que você não precisa mais ou use a Limpeza completa.",
  "The disk is running out of space": "O disco está ficando sem espaço",
  "Free up space with Full cleanup.": "Libere espaço com a Limpeza completa.",
  "The disk is slower than expected": "O disco está mais lento que o esperado",
  "Open the report for details.": "Abra o relatório para ver os detalhes.",
  "Some system services failed": "Alguns serviços do sistema falharam",
  "See which services failed and why. You can clear the failure from there.": "Veja quais serviços falharam e por quê. Você pode limpar a falha por lá.",
  "A disk may be about to fail": "Um disco pode estar prestes a falhar",
  "Back up your files now.": "Faça backup dos seus arquivos agora.",
  "A disk is showing warning signs": "Um disco está mostrando sinais de alerta",
  "Back up your files and open the report for details.": "Faça backup dos seus arquivos e abra o relatório para ver os detalhes.",
  "Disk health could not be checked": "Não foi possível verificar a saúde do disco",

  // Usage panel: header, summary, table
  "WHAT IS USING YOUR COMPUTER": "O QUE ESTÁ USANDO SEU COMPUTADOR",
  "Back to Doctor": "Voltar ao Doctor",
  "See what is using memory and CPU": "Ver o que está usando memória e CPU",
  "Live": "Ao vivo",
  "Paused": "Pausado",
  "Stale": "Desatualizado",
  "Updates every %d seconds. Click to pause.": "Atualiza a cada %d segundos. Clique para pausar.",
  "Paused. Click to resume updates.": "Pausado. Clique para retomar as atualizações.",
  "Showing old data. The next refresh may fix it.": "Mostrando dados antigos. A próxima atualização pode resolver.",
  "Name": "Nome",
  "CPU": "CPU",
  "Sort by name (A to Z)": "Ordenar por nome (A a Z)",
  "Sort by memory (RAM) in use": "Ordenar por memória (RAM) em uso",
  "Sort by processor use (share of the whole computer)": "Ordenar por uso do processador (parte do computador inteiro)",
  "Measuring CPU, available in a few seconds": "Medindo o processador, disponível em alguns segundos",
  "%s of %s in use (%s)": "%s de %s em uso (%s)",
  "Programs": "Programas",
  "System": "Sistema",
  "Free": "Livre",
  "Compressed memory: %s of RAM, holding %s of data (idle programs, squeezed). Already counted above, not extra.": "Memória comprimida: %s de RAM, guardando %s de dados (programas parados, espremidos). Já contada acima, não é extra.",
  "%s busy · %d core": "%s ocupado · %d núcleo",
  "%s busy · %d cores": "%s ocupado · %d núcleos",
  "Memory use: programs %s, compressed memory %s, system %s, free %s": "Uso de memória: programas %s, memória comprimida %s, sistema %s, livre %s",
  "Processor use: %s": "Uso do processador: %s",
  "Showing data from %s ago. Couldn't refresh.": "Mostrando dados de %s atrás. Não foi possível atualizar.",
  "Try again": "Tentar de novo",
  "%d s": "%d s",
  "%d min": "%d min",
  "Updated %s ago": "Atualizado há %s",
  "Updated just now": "Atualizado agora",
  "Order paused while you point at the list": "Ordem pausada enquanto você aponta para a lista",
  "Reading what is running\u2026": "Lendo o que está rodando\u2026",
  "Measuring CPU\u2026 numbers appear in a few seconds": "Medindo o processador\u2026 os números aparecem em poucos segundos",
  "Shared memory is split fairly between programs, so nothing is counted twice. Bars compare programs with each other.": "A memória compartilhada é dividida de forma justa entre os programas, então nada é contado duas vezes. As barras comparam os programas entre si.",
  "~ means an estimate.": "~ significa estimativa.",
  "Open in terminal (top)": "Abrir no terminal (top)",
  "No program details available": "Nenhum detalhe de programa disponível",
  "The system answered, but did not share any information about running programs. The totals above are still correct.": "O sistema respondeu, mas não compartilhou informações sobre os programas em execução. Os totais acima continuam corretos.",
  "Couldn't read what is running": "Não foi possível ler o que está rodando",
  "Nothing was changed on your computer.": "Nada foi alterado no seu computador.",
  "The list could not be collected because the system took too long to answer.": "A lista não pôde ser coletada porque o sistema demorou demais para responder.",
  "The list of running programs could not be read.": "A lista de programas em execução não pôde ser lida.",
  "The system answered in a way that could not be understood.": "O sistema respondeu de um jeito que não foi possível entender.",
  "Technical detail: usage collector timed out after %d s.": "Detalhe técnico: o coletor de uso excedeu o tempo após %d s.",
  "Technical detail: usage collector exited with code %d.": "Detalhe técnico: o coletor de uso terminou com o código %d.",
  "Technical detail: usage collector returned an unreadable answer.": "Detalhe técnico: o coletor de uso devolveu uma resposta ilegível.",
  "%d process": "%d processo",
  "%d processes": "%d processos",
  "Program file: %s · squeezed into compressed memory: %s (not counted in Memory)": "Arquivo do programa: %s · espremido na memória comprimida: %s (não entra na Memória)",
  "Process": "Processo",
  "ID": "ID",
  "Process ID: the number the system uses to identify a running process": "ID do processo: o número que o sistema usa para identificar um processo em execução",
  "+%d more small process (%s together)": "+%d processo pequeno a mais (%s juntos)",
  "+%d more small processes (%s together)": "+%d processos pequenos a mais (%s juntos)",
  "ID is the number the system gives each running process (PID). Handy if you want to look it up in a terminal.": "ID é o número que o sistema dá a cada processo em execução (PID). Útil para procurá-lo em um terminal.",
  "Open this list in a terminal": "Abrir esta lista em um terminal",
  "Processes of %s": "Processos de %s",

  // Usage panel: process termination
  "Close": "Fechar",
  "Confirm: closes %d process (%s)": "Confirmar: fecha %d processo (%s)",
  "Confirm: closes %d processes (%s)": "Confirmar: fecha %d processos (%s)",
  "Closing…": "Fechando…",
  "Force quit": "Forçar saída",
  "Confirm: force-quits %d process (%s)": "Confirmar: força saída de %d processo (%s)",
  "Confirm: force-quits %d processes (%s)": "Confirmar: força saída de %d processos (%s)",
  "Closed": "Fechado",
  "Closed %d": "Fechado: %d",
  "Already stopped": "Já encerrado",
  "Cancel": "Cancelar",
  "Close %s": "Fechar %s",
  "Force quit %s": "Forçar saída de %s",
  "Could not close": "Não foi possível fechar",
  "Still running": "Ainda em execução",
  "%d still running": "%d ainda em execução",
  "Owned by another user": "Pertence a outro usuário",
  "System process cannot be closed": "Processo do sistema não pode ser fechado",
  "Permission denied": "Permissão negada",
  "Protected process": "Processo protegido",
  "Protected: closing this would end your desktop session.": "Protegido: fechar isto encerraria sua sessão.",
  "Managed by %s; it may start again on its own.": "Gerenciado por %s; pode iniciar de novo sozinho.",
  "Restarted by %s": "Reiniciado por %s",
  "Stop service": "Parar serviço",
  "Stop service %s": "Parar serviço %s",
  "Confirm: stops %s until you start it again": "Confirmar: para %s até você iniciar de novo",
  "Stopping…": "Parando…",
  "Stopping %s…": "Parando %s…",
  "Stopped %s": "Parado: %s",
  "Start it again with: %s": "Inicie de novo com: %s",
  "Could not stop service": "Não foi possível parar o serviço",
  "Could not stop service (%s)": "Não foi possível parar o serviço (%s)",
  "Timed out (%s)": "Tempo esgotado (%s)",
  "Start again": "Iniciar de novo",
  "Start again %s": "Iniciar de novo %s",
  "Confirm: starts %s": "Confirmar: inicia %s",
  "Starting…": "Iniciando…",
  "Starting %s…": "Iniciando %s…",
  "Started %s": "Iniciado: %s",
  "Could not start service": "Não foi possível iniciar o serviço",
  "Could not start service (%s)": "Não foi possível iniciar o serviço (%s)",
  "Copy": "Copiar",
  "Copied": "Copiado",
  "Process already stopped": "Processo já encerrado",
  "Timed out": "Tempo esgotado",

  // Usage panel: process roles and program names
  "Tab or extension": "Aba ou extensão",
  "GPU process": "Processo da placa de vídeo",
  "Network service": "Serviço de rede",
  "Helper process": "Processo auxiliar",
  "Process launcher": "Iniciador de processos",
  "Crash reporter": "Relator de falhas",
  "Docker engine": "Motor do Docker",
  "Container runtime": "Executor de contêineres",
  "Container helpers": "Auxiliares de contêineres",
  "Container network helpers": "Auxiliares de rede de contêineres",
  "Nginx web server": "Servidor web Nginx",
  "Steam web helper": "Auxiliar web da Steam",
  "Uvicorn (Python web server)": "Uvicorn (servidor web Python)",
  "Quickshell (desktop shell)": "Quickshell (interface da área de trabalho)",
  "Terminal (foot)": "Terminal (foot)",
  "Audio server (pipewire)": "Servidor de áudio (pipewire)",
  "Audio session manager (wireplumber)": "Gerenciador de sessão de áudio (wireplumber)",
  "System journal": "Diário do sistema",
  "Network Manager": "Gerenciador de rede",
  "Shell (bash)": "Shell (bash)",
  "Shell (zsh)": "Shell (zsh)",
  "Shell (fish)": "Shell (fish)",
  "Electron app": "Aplicativo Electron",

  // Doctor: compressed-memory row and the always-available usage entry
  "%s of RAM": "%s de RAM",
  "Holds %s of data from idle programs, squeezed to take less room. Already counted in Memory above, not extra.": "Guarda %s de dados de programas parados, espremidos para ocupar menos espaço. Já contada na Memória acima, não é extra.",
  "Measuring…": "Medindo…",
  "Not available": "Indisponível",

  // Relative clock
  "now": "agora",
  "just now": "agora",
  "%ss ago": "há %ss",
  "%sm ago": "há %sm",
  "%sh ago": "há %sh",
  "%sd ago": "há %sd",
  "N/D": "N/D"
};

function format(template, params) {
  if (params === undefined || params === null) return template;
  var args = Array.isArray(params) ? params : [params];
  var idx = 0;
  return String(template).replace(/%[sd]/g, function() {
    return idx < args.length ? String(args[idx++]) : "";
  });
}

function t(key, params, localeOverride) {
  var rawLoc = localeOverride || detectLocale();
  var loc = String(rawLoc).toLowerCase().startsWith("pt") ? "pt" : "en";
  var str = key;
  if (loc === "pt" && pt && typeof pt[key] === "string") {
    str = pt[key];
  }
  if (params !== undefined && params !== null) {
    return format(str, params);
  }
  return str;
}

// Picks the singular or plural key for a count, then translates it. English and
// Portuguese (pt-BR, CLDR) both treat 1 as singular; Portuguese also treats 0 as
// singular. Keeps "(s)" hacks out of the strings.
function isSingular(n, loc) {
  var count = Math.abs(Number(n));
  if (loc === "pt") return count === 0 || count === 1;
  return count === 1;
}

function tn(n, singularKey, pluralKey, params, localeOverride) {
  var rawLoc = localeOverride || detectLocale();
  var loc = String(rawLoc).toLowerCase().startsWith("pt") ? "pt" : "en";
  return t(isSingular(n, loc) ? singularKey : pluralKey, params, localeOverride);
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = {
    tn: tn,
    detectLocale: detectLocale,
    LOCALE_OVERRIDE_ENV: LOCALE_OVERRIDE_ENV,
    t: t,
    format: format,
    pt: pt
  };
}
