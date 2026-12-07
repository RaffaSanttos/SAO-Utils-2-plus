# Monitor de RAM para SAO Utils 2

Widget detalhado de memória para o **SAO Utils 2** (Steam app 877280), feito para investigar e acompanhar problemas de RAM no PC.
Versão atual: **0.5.2**.

## O que tem aqui

| Pasta | Conteúdo |
|---|---|
| `Dev/com.ramscan.widget.monitor/` | Código-fonte do widget (QML + JS + `package.json`) |
| `Packages/com.ramscan.widget.monitor/` | Cópia instalada, a que o SAO Utils carrega (igual à de `Dev`) |
| `dist/Monitor de RAM.nvg` | Pacote pronto para instalar (ZIP com `package.json` na raiz) |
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
  - modos de teste de coleta: tudo ligado, sem lista de processos ou tudo pausado;
  - diagnóstico;
  - aviso de teste;
  - zerar a medição de crescimento.

## Instalar ou atualizar

1. No SAO Utils 2, abra **Preferences → Dev Options** e ligue **Unknown Sources**.
2. Abra **Preferences → Extensions → Install NVG Package** e escolha `dist/Monitor de RAM.nvg`.
3. Reinicie o SAO Utils. O widget aparece em **Widget Gallery → Basic Widgets → Monitor de RAM**.

Pastas soltas dentro de `Packages` **não** são carregadas: o pacote precisa ser instalado como `.nvg` pelo menos uma vez. Depois disso, basta editar os arquivos instalados em `SAO Utils 2\Packages\com.ramscan.widget.monitor\` e reiniciar o SAO Utils.

Para gerar o `.nvg` a partir do código:

```powershell
.\tools\build-nvg.ps1 -Source .\Dev\com.ramscan.widget.monitor -Out ".\dist\Monitor de RAM.nvg"
```

## Requisitos

- SAO Utils 2 com a extensão **WMI Data** (`com.gpbeta.data.wmi`, já vem instalada) ativa.
- Windows 10/11.

Veja `notes/descobertas.md` para tudo o que foi aprendido no caminho, incluindo os dois vazamentos de memória.
