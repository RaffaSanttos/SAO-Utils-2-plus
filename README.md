# Monitor de RAM e Kit RAMScan para SAO Utils 2

Extensões para o **SAO Utils 2** (Steam app 877280):

- **Monitor de RAM** (`com.ramscan.widget.monitor`, versão **0.6.0**): widget detalhado de memória, feito para investigar e acompanhar problemas de RAM no PC.
- **Kit RAMScan** (`com.ramscan.toolkit`, versão **0.1.1**): jogos da Steam, rede e disco, Pomodoro, uma fonte de dados, ações para o launcher e um preset de Barra de HP.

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

## Kit RAMScan

| Parte | Onde aparece | O que faz |
|---|---|---|
| **Jogos da Steam** | Widget Gallery | Lista os jogos instalados com a capa. Clique para jogar, botão do meio para abrir a pasta, busca, ordenação (recentes, nome, tamanho). Lê a biblioteca uma vez, a cada 6 h ou quando você clica em "Atualizar lista". |
| **Rede e Disco** | Widget Gallery | Latência ao vivo (um `ping -t` só), gráfico de 60 s, perda de pacotes, download e upload, espaço livre de cada disco. Popup quando um disco passa de 90% de uso. |
| **Foco (Pomodoro)** | Widget Gallery | Ciclos de 25/5 com pausa longa a cada 4 focos (tempos ajustáveis), popup e som do SAO no fim de cada fase. Continua contando mesmo depois de reiniciar o SAO Utils. |
| **Status do PC** | qualquer campo "Dados" (Barra de HP, HUD Custom…) | Valores novos: `commit`, `ram`, `pagefile` (%) e `commit-free` (GB). |
| **Ações do PC** | qualquer campo "Ação" (launcher, Quick Launch, Quick Menu) | Gerenciador de Tarefas, Monitor de Recursos, reiniciar o Explorer, limpar o DNS, plano de energia Alto desempenho/Equilibrado, Limpeza de Disco, encerrar um programa pelo nome, abrir um jogo da Steam pelo AppID. |
| **Barra de HP: saúde do PC** | Widget Gallery → presets | Barra de HP do SAO com CPU, RAM, Commit e GPU. A barra esvazia conforme o PC aperta. |

## Instalar ou atualizar

1. No SAO Utils 2, abra **Preferences → Dev Options** e ligue **Unknown Sources**.
2. Abra **Preferences → Extensions → Install NVG Package** e escolha `dist/Monitor de RAM.nvg` e/ou `dist/Kit RAMScan.nvg`.
3. Reinicie o SAO Utils. Os widgets aparecem na **Widget Gallery** (Monitor de RAM, Jogos da Steam, Rede e Disco, Foco).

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
