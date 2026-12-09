# Monitores de RAM e CPU e Kit RAMScan para SAO Utils 2

Extensões para o **SAO Utils 2** (Steam app 877280):

- **Monitor de RAM e Monitor de CPU** (`com.ramscan.widget.monitor`, versão **0.7.0**): widgets detalhados de memória e de processador, feitos para investigar e acompanhar o que pesa no PC.
- **Kit RAMScan** (`com.ramscan.toolkit`, versão **0.1.3**): jogos da Steam, rede e disco, Pomodoro, uma fonte de dados, ações para o launcher e um preset de Barra de HP.

## O que tem aqui

| Pasta | Conteúdo |
|---|---|
| `Dev/com.ramscan.widget.monitor/`, `Dev/com.ramscan.toolkit/` | Código-fonte (QML + JS + `package.json`) |
| `Packages/com.ramscan.*` | Cópias instaladas, as que o SAO Utils carrega (iguais às de `Dev`) |
| `dist/Monitor de RAM.nvg`, `dist/Kit RAMScan.nvg` | Pacotes prontos para instalar (ZIP com `package.json` na raiz) |
| `tools/` | Scripts: gerar o `.nvg`, medir a memória do SAO Utils, capturar o log de debug, gerar a imagem de preview |
| `logs/` | Logs das medições feitas durante a investigação dos vazamentos |
| `notes/` | Anotações: descobertas, vazamentos, APIs do SAO Utils, histórico de versões |
| `CLAUDE.md` | Contexto para o Claude Code continuar o trabalho em outro computador |

Este repositório fica na raiz da pasta `SAO Utils 2` (dentro da Steam). O `.gitignore` ignora todos os arquivos do programa e libera só os nossos.

## Funcionalidades

- **Cabeçalho fixo:** % de RAM em uso, barras de RAM e **commit** (RAM + arquivo de paginação).
- **Abas:**
  - **Resumo:** alertas, RAM física (em uso, modificada, standby, livre), commit e memória do kernel.
  - **Processos:** lista agrupada por nome ou por PID, ordenável, com crescimento nos últimos 5 minutos. Cada PID mostra o caminho do programa e os botões **Abrir local** e **Encerrar** (com confirmação; processos do sistema ficam protegidos).
  - **Histórico:** gráfico dos últimos 10 minutos.
  - **Hardware:** pentes de memória (tipo DDR, velocidade, slot).
  - **Avisos:** histórico das notificações (máximo 30) com o retrato do PC no momento de cada uma.
- **Notificações:**
  - Disparadas por commit ≥ 85%, RAM livre < 8% ou um processo que cresceu ≥ 500 MB.
  - Clicar abre o **popup oficial do SAO Utils** (`NVG.SystemCall.messageBox`) com um resumo de 3 linhas. O OK leva para a aba Avisos.
- **Modo compacto**, redimensionável, barra de rolagem.
- **Menu do botão direito:**
  - intervalo de atualização da lista de processos;
  - modos de coleta: tudo ligado, **processos via PowerShell** (a consulta roda fora do SAO Utils; experimental), sem lista de processos ou tudo pausado;
  - som SAO nos avisos (liga/desliga);
  - diagnóstico;
  - aviso de teste;
  - zerar a medição de crescimento.

## Monitor de CPU

Mesmo visual do Monitor de RAM: cabeçalho fixo com o % de CPU em uso, uma barra de CPU e outra de temperatura (ou de clock, quando não há sensor), e três abas.

- **Resumo:**
  - alertas;
  - gráfico dos últimos 5 minutos (uso total e tempo de kernel);
  - uma barra por thread lógico, sublinhando os pares do mesmo núcleo físico quando há Hyper-Threading;
  - divisão da carga em usuário, kernel, interrupções, DPC e ociosa, mais a fila do processador;
  - frequência atual comparada ao clock base (turbo ou economia), temperatura e o custo do próprio monitor.
- **Processos:** os 12 que mais usaram CPU no último intervalo, somados pelo nome e em % de toda a CPU, como no Gerenciador de Tarefas. O ✕ pede para o programa fechar, com confirmação; processos do Windows ficam bloqueados.
- **Sistema:** modelo, núcleos e threads, caches L2 e L3, virtualização, processos, threads, trocas de contexto e chamadas de sistema por segundo, e há quanto tempo o PC está ligado.
- **Alertas:**
  - CPU ≥ 90% por 30 s, dizendo quem mais usa;
  - um programa acima de 40% por 30 s;
  - fila maior que 2 por thread;
  - interrupções + DPC ≥ 10% (sinal de driver com problema);
  - clock abaixo de 70% do base com carga (plano de energia ou calor);
  - temperatura ≥ 80/90 °C.

  Se você ligar no menu, os alertas graves também abrem um popup do SAO.
- **Menu:** intervalo (1, 2 ou 5 s), modo compacto, popup, som, plano de energia (Alto desempenho/Equilibrado), Gerenciador de Tarefas e Monitor de Recursos.
- **Como coleta:** um único PowerShell fica rodando **fora** do SAO Utils (`util.js`, `cpuLoop`) e manda um quadro a cada intervalo. Ele lê os contadores `Win32_PerfFormattedData_Counters_ProcessorInformation` e `PerfOS_System` e o tempo de CPU de todos os processos numa chamada a `NtQuerySystemInformation`. Custa ~0,3% da CPU (medido num Xeon E5-1620) e fecha sozinho quando o SAO Utils fecha.

## Kit RAMScan

| Parte | Onde aparece | O que faz |
|---|---|---|
| **Jogos da Steam** | Widget Gallery | Lista os jogos instalados com a capa. Clique para jogar, botão do meio para abrir a pasta, busca, ordenação (recentes, nome, tamanho). Lê a biblioteca uma vez, a cada 6 h ou quando você clica em "Atualizar lista". |
| **Rede e Disco** | Widget Gallery | Latência ao vivo (um `ping -t` só), gráfico de 60 s, perda de pacotes, download e upload, espaço livre de cada disco. Popup quando um disco passa de 90% de uso. |
| **Foco (Pomodoro)** | Widget Gallery | Ciclos de 25/5 com pausa longa a cada 4 focos (tempos ajustáveis), popup e som do SAO no fim de cada fase. Continua contando mesmo depois de reiniciar o SAO Utils. |
| **Status do PC** | qualquer campo "Dados" (Barra de HP, HUD Custom…) | Valores novos: `commit`, `ram`, `pagefile` (%) e `commit-free` (GB). |
| **Ações do PC** | qualquer campo "Ação" (launcher, Quick Launch, Quick Menu) | Gerenciador de Tarefas, Monitor de Recursos, reiniciar o Explorer, limpar o DNS, plano de energia Alto desempenho/Equilibrado, Limpeza de Disco, encerrar um programa pelo nome, abrir um jogo da Steam pelo AppID. |
| **Barra de HP: saúde do PC** | Widget Gallery → presets | Barra de HP do SAO com CPU, RAM, Commit e GPU. A barra esvazia conforme o PC aperta. |

### Perfil técnico no launcher

O painel do item **user** do launcher (tema SAO) agora é técnico. O título é o nome do PC, a figura é um diagrama do hardware e o texto traz as especificações. Antes eram "Kirito", o boneco e "Welcome to Sword Art Online!".

- **Diagrama:** `tools/profile-image.ps1` gera `Packages/com.ramscan.toolkit/Images/profile-pc.png` a partir do hardware deste PC. Rode de novo se trocar alguma peça.
- **Configuração:** fica em `Configs/system/launcher/menu.xml`, no item `user`: `<label>`, `<text>` e `<image>` (uma URL `file:///`).
- Na Barra de HP, os rótulos "Kirito" e "Asuna" viraram **CPU** e **RAM**, que são o que ela mede. Isso fica em `Configs/system/widgets/<id>.xml`, nos campos `label`.

Esses arquivos de `Configs/` não estão no repositório.

## Instalar ou atualizar

1. No SAO Utils 2, abra **Preferences → Dev Options** e ligue **Unknown Sources**.
2. Abra **Preferences → Extensions → Install NVG Package** e escolha `dist/Monitor de RAM.nvg` e/ou `dist/Kit RAMScan.nvg`.
3. Reinicie o SAO Utils. Os widgets aparecem na **Widget Gallery** (Monitor de RAM, Monitor de CPU, Jogos da Steam, Rede e Disco, Foco).

Pastas soltas dentro de `Packages` **não** são carregadas: o pacote precisa ser instalado como `.nvg` pelo menos uma vez. Depois disso, basta editar os arquivos instalados em `SAO Utils 2\Packages\com.ramscan.widget.monitor\` e reiniciar o SAO Utils.

Para gerar o `.nvg` a partir do código:

```powershell
.\tools\build-nvg.ps1 -Source .\Dev\com.ramscan.widget.monitor -Out ".\dist\Monitor de RAM.nvg"
.\tools\build-nvg.ps1 -Source .\Dev\com.ramscan.toolkit -Out ".\dist\Kit RAMScan.nvg"
```

As imagens de preview do kit são geradas com `tools\preview-toolkit.ps1`.

## Requisitos

- SAO Utils 2 com a extensão **WMI Data** (`com.gpbeta.data.wmi`, já vem instalada) ativa.
- Windows 10/11.

Veja `notes/descobertas.md` para tudo o que foi aprendido no caminho, incluindo os dois vazamentos de memória.
