# Monitores de RAM, CPU e GPU e Kit RAMScan para SAO Utils 2

Extensões para o **SAO Utils 2** (Steam app 877280):

- **Monitores de RAM, CPU e GPU** (`com.ramscan.widget.monitor`, versão **0.9.0**): widgets detalhados de memória, processador e placa de vídeo, feitos para investigar e acompanhar o que pesa no PC. Um único coletor fora do SAO Utils alimenta os três.
- **Kit RAMScan** (`com.ramscan.toolkit`, versão **0.3.0**): jogos da Steam (com tempo de sessão e lembrete de pausa), rede com análise de latência, espaço, saúde e limpeza rápida dos discos, saúde do Windows (com diagnóstico para copiar), Pomodoro, uma fonte de dados, ações para o launcher e um preset de Barra de HP.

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
- **Menu:** modo compacto, popup, som, plano de energia (Alto desempenho/Equilibrado), Gerenciador de Tarefas e Monitor de Recursos.
- **Temperatura:** do LibreHardwareMonitor, quando ele está aberto; senão, do sensor do Windows (quando existe).

## Monitor de GPU

Mesmo visual, com os números do Gerenciador de Tarefas.

- **Resumo:** alertas, gráfico de 5 minutos (uso da GPU e VRAM), cada motor (3D, cópia, decodificar e codificar vídeo, computação), memória de vídeo dedicada e compartilhada e, com o LibreHardwareMonitor aberto, temperatura, ponto mais quente, clocks, ventoinha e consumo.
- **Processos:** os programas que usam a GPU (uso do motor mais ocupado e VRAM de cada um, somados pelo nome).
- **Placa:** nome, memória, versão e data do driver (avisa quando o driver tem mais de um ano) e outras placas.
- **Alertas:** GPU acima de 95% por 30 s, VRAM acima de 90% e temperatura (83/90 °C).
- **Jogos:** com um jogo da Steam aberto, o **gargalo ao vivo** (últimos ~30 s): GPU no limite (≥ 92%), CPU limitando (GPU abaixo de 75% com um núcleo ≥ 90%), VRAM cheia (≥ 95%) ou FPS travado pelo jogo. Embaixo, as últimas sessões (as 10 mais recentes de até 20 guardadas).
- **Resumo da sessão:** quando o jogo fecha, um popup do SAO com duração, CPU e GPU (média e pico), temperatura máxima, ping médio para 1.1.1.1, perda e o gargalo dominante. Só sessões de 2 min ou mais. Os resumos ficam em `%LOCALAPPDATA%\RAMScan\sessions.json` (só os 20 últimos, poucos KB). Dá para desligar no menu do Monitor de GPU.

## Coletor compartilhado e "Sensores RAMScan"

- Um único PowerShell (`scripts/collector.ps1`) roda **fora** do SAO Utils e manda um quadro a cada 2 s para os monitores de CPU, GPU e RAM. Ele fecha sozinho quando o SAO Utils fecha.
- Lê tudo por APIs nativas, sem WMI a cada quadro: processos por `NtQuerySystemInformation`, CPU e GPU por contadores PDH com nomes em inglês (não dependem do idioma do Windows). Custa ~0,2–0,3% da CPU (Xeon E5-1620).
- **Hub:** os widgets se encontram pelo `util.js` (uma biblioteca `.pragma library`, carregada uma vez para todo o SAO Utils). Cada widget tem um `CollectorClient.qml`; um deles (o dono) roda o coletor e o hub entrega cada quadro a todos. Se o dono sair ou o coletor ficar 30 s calado, outro assume.
- A fonte de dados **Sensores RAMScan** (`nvg://monitor.widget.ramscan.com/data`) também entra no hub. Ela serve para a Barra de HP e o HUD Custom: valores `cpu`, `gpu`, `vram` (%), `cpu-temp` e `gpu-temp` (°C, com o LibreHardwareMonitor).
- **Durante um jogo** o coletor fica mais leve: lista de processos a cada 30 s (em vez de 6 s), sensores a cada 20 s e os widgets redesenham a cada 4 s.
- No Monitor de RAM, o modo de coleta padrão passou a ser **Coletor compartilhado**: a lista de processos vem do coletor, sem consultas WMI dentro do SAO Utils (a causa do vazamento 2). Os modos antigos continuam no menu "Teste de memória (coleta)".

## Kit RAMScan

| Parte | Onde aparece | O que faz |
|---|---|---|
| **Jogos da Steam** | Widget Gallery | Lista os jogos instalados com a capa. Clique para jogar, botão do meio para abrir a pasta, busca, ordenação (recentes, nome, tamanho, tempo de sessão). Lê a biblioteca uma vez, a cada 6 h ou quando você clica em "Atualizar lista". **Tempo de sessão:** a cada 10 s um `reg query` vê qual jogo da Steam está aberto; o card mostra "EM JOGO" e, ao passar o mouse, a última sessão e o total registrado. Só o tempo é guardado (por jogo: total, número de sessões, última e mais longa). **Lembrete de pausa:** popup e som a cada 2 h na mesma sessão (1 h, 1 h 30, 3 h ou desligado, no menu). |
| **Rede e Disco** | Widget Gallery | Três abas. **Rede:** latência ao vivo (um `ping -t` só), gráfico de 60 s, perda, download e upload. **Latência:** os últimos 5 minutos em detalhe (mínima, média, máxima, 95%, jitter, picos, perda, distribuição) e um veredito para jogos online; o endereço pode ser digitado. **Discos:** espaço livre (popup acima de 90%) e a saúde dos discos físicos: estado do Windows, erros de disco no log do sistema dos últimos 7 dias e, com o LibreHardwareMonitor, temperatura e desgaste (verificada a cada 30 min). **Limpeza rápida:** mede (só quando você pede) os temporários com mais de 24 h, os relatórios de travamento e a lixeira, com botão de limpar para cada um (sempre com confirmação); o cache do Windows Update aparece com um atalho para a Limpeza de Disco, que pede administrador. |
| **Saúde do Windows** | Widget Gallery | Aba **Avisos:** reinício pendente, antivírus e proteção em tempo real, última verificação do Defender, firewall, última atualização instalada e há quanto tempo o PC não reinicia, cada um com botão para a tela certa do Windows. Aba **Inicialização:** os programas que abrem com o Windows, com liga/desliga igual ao do Gerenciador de Tarefas para os do seu usuário (os do sistema abrem o Gerenciador, que pede administrador). Verifica a cada 15 min. **Copiar diagnóstico do PC:** junta sistema, peças, discos, volumes, rede, plano de energia, quem usa mais memória e os avisos num texto e copia para a área de transferência (nada é enviado). |
| **Foco (Pomodoro)** | Widget Gallery | Ciclos de 25/5 com pausa longa a cada 4 focos (tempos ajustáveis), popup e som do SAO no fim de cada fase. Continua contando mesmo depois de reiniciar o SAO Utils. |
| **Status do PC** | qualquer campo "Dados" (Barra de HP, HUD Custom…) | Valores novos: `commit`, `ram`, `pagefile` (%) e `commit-free` (GB). |
| **Ações do PC** | qualquer campo "Ação" (launcher, Quick Launch, Quick Menu) | Gerenciador de Tarefas, Monitor de Recursos, reiniciar o Explorer, limpar o DNS, plano de energia Alto desempenho/Equilibrado, Limpeza de Disco, encerrar um programa pelo nome, abrir um jogo da Steam pelo AppID, abrir o LibreHardwareMonitor (procura o .exe sozinho), liberar a memória em espera (pede administrador) e verificar a saúde do Windows agora (com o widget Saúde no desktop). |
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
3. Reinicie o SAO Utils. Os widgets aparecem na **Widget Gallery** (Monitor de RAM, Monitor de CPU, Monitor de GPU, Jogos da Steam, Rede e Disco, Saúde do Windows, Foco).

Pastas soltas dentro de `Packages` **não** são carregadas: o pacote precisa ser instalado como `.nvg` pelo menos uma vez. Depois disso, basta editar os arquivos instalados em `SAO Utils 2\Packages\com.ramscan.widget.monitor\` e reiniciar o SAO Utils.

Para gerar o `.nvg` a partir do código:

```powershell
.\tools\build-nvg.ps1 -Source .\Dev\com.ramscan.widget.monitor -Out ".\dist\Monitor de RAM.nvg"
.\tools\build-nvg.ps1 -Source .\Dev\com.ramscan.toolkit -Out ".\dist\Kit RAMScan.nvg"
```

As imagens de preview são geradas com `tools\preview-toolkit.ps1`, `tools\preview-cpu.ps1` e `tools\preview-gpu.ps1`.

Para testar o coletor no terminal (mostra os quadros JSON):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Packages\com.ramscan.widget.monitor\scripts\collector.ps1 2000
```

## Requisitos

- SAO Utils 2 com a extensão **WMI Data** (`com.gpbeta.data.wmi`, já vem instalada) ativa.
- Windows 10/11.
- Opcional: [LibreHardwareMonitor](https://github.com/LibreHardwareMonitor/LibreHardwareMonitor) aberto (como administrador) para temperaturas, clocks, ventoinha e desgaste dos discos.

Veja `notes/descobertas.md` para tudo o que foi aprendido no caminho, incluindo os dois vazamentos de memória.
