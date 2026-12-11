# Descobertas (05–07/12/2026)

## As duas instalações do SAO Utils

| Pasta | App Steam | Situação |
|---|---|---|
| `steamapps\common\SAO Utils` | 786520 (Beta, paga) | instalada, não usada |
| `steamapps\common\SAO Utils 2` | 877280 (Progressive) | **é a usada** |

A conta Steam deste PC **não tem** a Beta paga.

## Vazamento 1: NERvService.exe (principal, ~6–7 GB por hora)

- **Causa:** o `NERvService.exe` usa o appid 786520 (Beta). Numa conta sem a Beta, o `SteamAPI_Init` falha a cada 5 s com "connect to global user failed", e **cada tentativa vaza cerca de 9,5 MB**.
- **Correção:** Preferences → General → **Steam Features: OFF**.
  - Isso para o NERvService e o NERvSteam.
  - A opção continua desligada depois de reiniciar.
  - Foi verificado: sem novas tentativas, e o NERvService não sobe mais.
- **Efeito colateral:** sem os recursos da Steam (Oficina/Workshop) enquanto estiver desligado.
- **Prova:** `logs/sao-debug*.log`, capturados com `tools/dbwin.ps1`.

## Vazamento 2: o próprio widget, via extensão WMI

- **Sintoma:** com o widget aberto, o `SAO Utils.exe` crescia cerca de 6 MB/min.
- **Isolamento** (`logs/sao-mem3.log` e `logs/sao-mem4.log`):
  - "Tudo pausado": memória parada em 316 MB.
  - Voltando para "Tudo ligado": volta a subir.
  - O crescimento acompanha a consulta `Win32_Process` (cerca de 200 processos): **cada consulta deixa uns 0,5 MB para trás**, dentro da extensão WMI. Contadores de memória e a interface não vazam.
- **Correção (0.4.1):**
  - Com a aba Processos aberta: a lista atualiza no intervalo escolhido (3/5/10/30 s).
  - Fora dela: uma vez por minuto.
  - Caminhos dos executáveis: a cada 60 s com a aba aberta, a cada 5 min fora dela.
- **Resultado:** cerca de 0,6 MB/min (uns 35 MB/hora), cerca de **10 vezes menos**.
- **Ideia para reduzir ainda mais:** consultar a cada 5 min fora da aba. O custo é que o alerta de crescimento fica mais lento.
- **Outra observação:** abrir uma `NVG.Window` própria (janela com NERvGear.Controls) custou cerca de 240 MB de uma vez. Por isso o aviso usa o popup oficial.

## Commit × working set

- **Commit:** memória reservada pelos programas. O limite é a RAM + o arquivo de paginação. Se o commit chega ao limite, os programas falham, mesmo com RAM "livre".
- **Working set:** a parte que está de fato na RAM física.
- Um processo com commit alto e working set baixo está guardando memória no arquivo de paginação.

## Plataforma SAO Utils 2 / NERvGear (Qt 5, QML)

- **Pacote:**
  - `package.json` com `name`, `version`, `title`, `description` e `engines`;
  - `resources` com `catalog: "widget"`, `entry` e `preview`;
  - a URL do pacote é o nome invertido: `com.ramscan.widget.monitor` vira `nvg://monitor.widget.ramscan.com/widget`.
- **Widget:** `import NERvGear.Templates 1.0 as T`, depois `T.Widget { title; solid; resizable; menu; implicitWidth/Height }`.
  - `widget.settings.x = v` salva o valor entre sessões.
- **Dados WMI:** `NVG.DataSource { configuration }` + `NVG.DataSourceRawOutput { source; result }`. Configuração:
  ```js
  { mode: 0, unit: "", interval, process: [],
    source: "nvg://wmi.data.gpbeta.com/data", value: "query",
    update: { source: "ROOT\\CIMV2", query, script } }
  ```
  Sem `ROOT\\CIMV2`, nenhum dado chega. O `script` recebe `objects` e deve escrever em `this.current`.
- **Notificação pequena:** `NVG.Notification`. Propriedades vistas no binário: `active`, `title`, `message`, `icon`, `color`, `width`, `height`. Sinais: `accepted` e `rejected`.
- **Popup oficial** (o mesmo do "Good Day! It's 3 pm now." do agendador): `NVG.SystemCall.messageBox({ title, text, modal })`.
  - Devolve uma Promise.
  - `modal: true` é o estilo de confirmação (usado no "confirmar antes de executar"). O `then` dispara no OK.
  - O texto mostra cerca de **3 linhas**; o resto é cortado com "...".
  - A ação de sistema `nvg://system/action#notify` faz exatamente isso: notificação pequena primeiro, depois `messageBox`.
- **Outros recursos:**
  - `NVG.SystemCall.execute(path, args)` executa programas (`explorer /select,...` e `taskkill`);
  - `NVG.SystemCall.playSound(NVG.SFX.X)`;
  - existem `popupDialog` e `popupMenu`.
- **Peculiaridades do motor QML:**
  - regex com lookahead não funciona direito; o separador de milhar é feito à mão;
  - não pode haver dois handlers do mesmo sinal no mesmo objeto;
  - um `Repeater` com array JS como model recria os delegates; use um número como model e indexe o array.
- **Configurações de desenvolvedor:** em `Configs\system\core.xml`, ligar `options_on` e `unknown_sources_on`.

## Oficina (Workshop)

Dá para publicar pacotes `.nvg` na Oficina do SAO Utils, mas é preciso uma conta que tenha o app. Na conta deste PC (sem a Beta) não dá. Publicar exige o OK explícito do dono.

## Histórico de versões

| Versão | Mudanças |
|---|---|
| 0.1–0.2 | widget básico; correção do "Sem dados" (ROOT\CIMV2); abas + rolagem + redimensionável |
| 0.3 | ações por processo (abrir local / encerrar com confirmação), notificações, modo compacto, preview |
| 0.4.0 | aba Avisos (histórico de notificações com detalhes), modos de teste de coleta |
| 0.4.1 | correção do vazamento: lista de processos rápida só com a aba aberta |
| 0.5.0 | janela própria de aviso (descartada: custava cerca de 240 MB) |
| 0.5.1 | clique na notificação passa a abrir o popup oficial (`messageBox`) |
| 0.5.2 | resumo de 3 linhas no popup + OK leva para a aba Avisos |
| 0.6.0 | som SAO nos avisos (desligável) + modo "Processos via PowerShell (fora do SAO Utils)" |
| 0.7.0 | novo widget **Monitor de CPU** no mesmo pacote; `package.json` regravado (a descrição em pt estava com acentos em codificação dupla) |
| 0.8.0 | novo **Monitor de GPU**; fonte de dados **Sensores RAMScan** com o **coletor único** (`scripts/collector.ps1`) para CPU, GPU e a lista de processos da RAM; temperaturas do LibreHardwareMonitor |
| 0.9.0 | **hub** no `util.js` (um coletor de verdade para todos os widgets); aba **Jogos** no Monitor de GPU (gargalo ao vivo, últimas sessões); resumo da sessão ao fechar o jogo; coleta leve durante o jogo |

# Descobertas (07/12/2026): estendendo o SAO Utils além de widgets

- **Qt 5.13.2** (em `win64/Qt5Core.dll`), mas o motor aceita `?.` e `??`.
- **Tipos de recurso** num `package.json` (`catalog`):
  - `widget`, `data`, `action`, `preset/widget`, `preset/sfx`, `theme/widget`, `launcher`, `dialog`;
  - `icon/*`, `background`, `sfx/...`;
  - `com.gpbeta.hud-element` (elemento do HUD Custom), `com.gpbeta.hp-bar` (estilo da Barra de HP).
- **Fonte de dados própria:** `T.Data { T.Value { name; title; minimum; maximum; unit; units; interval; update.execute } }`.
  - No `execute`, use o `id` do valor (e não `this`) para mudar `current` e `status` (`T.Value.Ready`/`Loading`/`Null`/`Error`).
  - Dá para guardar `NVG.DataSource` como propriedade do `T.Data` e usar o resultado nos valores.
  - URL: o nome do pacote invertido + `location`, por exemplo `nvg://toolkit.ramscan.com/data`, valor `commit`.
- **Ação própria:** `T.Action { title; execute: function () { return new Promise(...) }; preference: PreferenceGroup {...} }`. A escolha do usuário chega em `configuration`.
- **Preset de widget:** um JSON `{ "source": "<url do widget>", "settings": "<arquivo>.xml" }` mais o XML com as configurações (`<map>`, `<list>`, `<value name>`).
- **Barra de HP (`nvg://hp-bar.widget.gpbeta.com/widget`):**
  - `main` e `extra[]` têm cada um `label`, `data` (configuração de fonte de dados) e `icon`;
  - o preset oficial usa `"mode":1` com CPU e RAM (é o que aparece como Kirito/Asuna);
  - `LV` vem de `nvg://system/data#user` (`level`), e o visual de "carregando" vem da bateria.
- **Dados de sistema** (`nvg://system/data#...`):
  - `cpu`: `load`, `temperature`;
  - `ram`: `physical`, `virtual`;
  - `gpu`: `load`, `ram-dedicated`, `ram-shared`;
  - `hdd`: `space`;
  - `network`: `download`, `upload`;
  - `power`: `ac-status`, `battery-status`, `life-time`;
  - `system`: `current-time`, `current-date`, `user-name`, `device-uptime`;
  - `misc`: `script-value`, `custom-command`.
  - Nomes tirados dos presets e de `Packages/system/qml/impl/implplugin.dll`.
- **`custom-command`** (`nvg://system/data#misc`): `update: { program, arguments, directory, channel: 0, mode, execute }`.
  - `mode: 0` roda o programa a cada `interval`; `mode: 1` mantém o processo vivo, como o `ping -t`.
  - O `execute` lê a saída com `process.readAll()`.
  - Se a saída se repete igualzinha, o `resultChanged` não dispara. Por isso o kit põe um carimbo de tempo na frente.
- **PowerShell por `-EncodedCommand`:** base64 de UTF-16LE (`kit.js`, `encodePs`).
  - Cada execução custa cerca de 1,2 a 1,5 s e uns 70 MB **só durante a execução**, num processo separado.
  - A saída da barra de progresso (CLIXML) some com `$ProgressPreference = 'SilentlyContinue'`.
  - Caracteres não ASCII saem como `\uXXXX` para não depender da página de código do console.
- **Steam:**
  - o caminho fica no registro (`HKCU\Software\Valve\Steam`, `SteamPath`);
  - as bibliotecas ficam em `steamapps/libraryfolders.vdf`; os jogos, em `appmanifest_<id>.acf` (`name`, `LastPlayed`, `SizeOnDisk`, `StateFlags` = 4 quando instalado);
  - as capas ficam em `appcache/librarycache/<id>/header.jpg`. Na Steam nova o arquivo pode ter nome de hash, e aí o kit escolhe o JPG com proporção mais perto de 460×215;
  - para abrir um jogo: `steam://rungameid/<id>`.
- **Vazamento 2, nova tentativa (0.6.0):** o modo "Processos via PowerShell" faz a mesma consulta `Win32_Process` com `Get-CimInstance`, num processo que termina logo depois.
  - A hipótese é que o vazamento fique nesse processo, e não no `SAO Utils.exe`.
  - **Ainda falta medir** com `tools/sample-memory.ps1`.

# Descobertas (08/12/2026): Monitor de CPU

- **Um PowerShell persistente** (`custom-command` com `mode: 1`, como o `ping -t`) entrega um quadro por intervalo.
  - Cada quadro é escrito com um único `[Console]::Out.Write` + `Flush`.
  - No QML, a primeira linha do `result` é o carimbo do `STAMPED_READ`: ela é tirada **antes** de juntar os pedaços no buffer, para não cair no meio do JSON.
  - Se o pipe fechar, a escrita falha e o script sai (`catch { exit }`). O script também sai se o processo pai (o SAO Utils) sumir.
- **Tempo de CPU por processo:**
  - `Get-Process` + `TotalProcessorTime` custa **~2 s de CPU por passada** (~330 processos), porque cada processo protegido gera uma exceção.
  - `NtQuerySystemInformation(5)` via `Add-Type` custa ~7 ms e lê todos os processos, sem abrir handle de nenhum.
  - Offsets no x64: `UserTime` 40, `KernelTime` 48, `ImageName` 56 (o ponteiro fica em 64), `UniqueProcessId` 80. Os tempos vêm em unidades de 100 ns.
  - O `Add-Type` leva ~0,5 s, uma vez só, na partida.
- **Contadores sem tradução:**
  - Os nomes do `Get-Counter` mudam com o idioma do Windows ("Processador"), por isso o monitor usa as classes WMI.
  - `Win32_PerfFormattedData_Counters_ProcessorInformation` dá por thread (`"0,3"`, `"_Total"`): `PercentProcessorTime`, `PercentUserTime`, `PercentPrivilegedTime` (inclui interrupções e DPC), `PercentInterruptTime`, `PercentDPCTime`, `ProcessorFrequency` (o clock base) e `PercentProcessorPerformance` (o clock atual em % do base; passa de 100 no turbo).
  - `Win32_PerfFormattedData_PerfOS_System` dá `ProcessorQueueLength`, `ContextSwitchesPersec`, `SystemCallsPersec`, `Processes`, `Threads` e `SystemUpTime`.
  - Com uma `New-CimSession` reaproveitada, cada consulta custa ~10 ms de CPU no PowerShell.
- **Custo medido:** quadro a cada ~2 s, e o PowerShell do monitor gasta 0,2–0,6% da CPU, no máximo 3,6% no 1º quadro. O 1º quadro chega 4 a 7 s depois de iniciar.
- **Temperatura:** vem de `nvg://system/data#cpu`, valor `temperature`, quando existe. Muitos PCs não têm sensor legível, e aí o widget mostra "sem sensor" e troca a barra TEMP por CLOCK.
- **Ainda falta conferir no SAO Utils:** se trocar o intervalo no menu realmente encerra o PowerShell antigo. Se não encerrar, ele continua até o SAO Utils fechar. Confira com `Get-Process powershell`.
- **`NVG.SystemCall.openLink` abre o link no navegador interno do SAO Utils** (uma janela curva). Protocolos como `steam://` e `ms-settings:` dão `ERR_UNKNOWN_URL_SCHEME`.
  - Para entregar o link ao Windows, use `NVG.SystemCall.execute("explorer", "steam://…")` (Kit 0.1.2) ou `Qt.openUrlExternally`, como fazem os widgets oficiais `web` e `bangumi`.
- **Painel de informação do launcher (tema SAO, `PanelView.qml`):** mostra os campos `label`, `image` e `text` do item.
  - O texto tem área de ~210×130 px, em fonte de 15 px.
  - A imagem é um `NVG.ImageSource` de até 210×210 px. O `menu.xml` aceita `<image>` com uma URL `file:///` (texto puro, como o `<label>`).
  - O `menu.xml` só é regravado quando o menu é editado. Os XML dos widgets são regravados quando o widget muda (mover, editar), por isso edite com o SAO Utils recém-aberto e reinicie logo em seguida.

# Descobertas (09/12/2026): coletor único, GPU e Kit 0.2.0

- **Limite do `-EncodedCommand`:** o coletor com o C# embutido passava de 32 mil caracteres na linha de comando (`spawn ENAMETOOLONG` no node; o `CreateProcess` do SAO teria o mesmo limite). Agora ele é um arquivo do pacote (`scripts/collector.ps1`, só ASCII), rodado com `-File "<caminho>"`. O caminho vem de `Qt.resolvedUrl("../scripts/collector.ps1")`, convertido de `file:///…%20…` para `D:\…` (`util.js`, `localPath`).
- **Compartilhar um PowerShell entre widgets:** quem inicia o coletor é um `T.Data` (`qml/MonitorData.qml`, recurso `/data` do pacote do monitor). Os widgets leem o JSON pelo valor `frame` (e a RAM pelo valor `processes`) com uma `NVG.DataSource` normal (`util.js`, `sensors()`). **Ainda falta confirmar no SAO Utils** que um `T.Value` entrega texto (até agora só números foram usados) e que o `T.Data` é criado uma vez só. Se a fonte não responder em 25 s, cada widget abre o próprio coletor (`fallback`).
- **Contadores PDH em vez de WMI:** `PdhAddEnglishCounter` aceita os nomes em inglês em qualquer idioma do Windows. Com `PdhGetFormattedCounterArray` e curinga `(*)`, a lista de instâncias acompanha os processos novos.
  - Formato `0x8200` (`PDH_FMT_DOUBLE | PDH_FMT_NOCAP100`): sem o NOCAP, o `% Processor Performance` (turbo) fica preso em 100.
  - Cada item do array tem 24 bytes no x64: ponteiro do nome, status (0 ou 1 = válido), e o double no offset 16.
  - Uma leitura de CPU + GPU custa ~4–7 ms. A mesma consulta de GPU pelo WMI (`Win32_PerfFormattedData_GPUPerformanceCounters_GPUEngine`, ~430 instâncias) custava ~300 ms.
- **GPU como no Gerenciador de Tarefas:** a instância do `GPU Engine` é `pid_<pid>_luid_<luid>_phys_<n>_eng_<n>_engtype_<tipo>`. Somando os processos por motor (`luid…eng_N`) e pegando o motor mais ocupado chega-se ao "% de GPU". Por processo, o uso é o do motor mais ocupado dele. VRAM: `GPU Adapter Memory` (dedicada/compartilhada por adaptador) e `GPU Process Memory`.
- **Memória total da placa:** `HardwareInformation.qwMemorySize` na chave de classe de vídeo `{4d36e968-e325-11ce-bfc1-08002be10318}\000N` (o `AdapterRAM` do WMI para em 4 GB). As entradas "Microsoft Remote Display Adapter" não têm esse valor e são ignoradas.
- **`NtQuerySystemInformation(5)`, mais offsets no x64:** `CreateTime` 32, `InheritedFromUniqueProcessId` 88, `HandleCount` 96, `WorkingSetSize` 144, `PrivatePageCount` 200. O caminho do executável vem de `QueryFullProcessImageName` (com `PROCESS_QUERY_LIMITED_INFORMATION`), guardado em cache por PID + hora de criação.
- **LibreHardwareMonitor:** publica `root/LibreHardwareMonitor` (classes `Sensor` e `Hardware`) enquanto está aberto. O OpenHardwareMonitor usa `root/OpenHardwareMonitor` com o mesmo formato. Os identificadores começam com `/intelcpu`, `/amdcpu`, `/gpu-nvidia`, `/gpu-amd`, `/hdd`, `/nvme`. **Não testado aqui** (o programa não está instalado neste PC).
- **Steam, jogo aberto:** `HKCU\Software\Valve\Steam\Apps\<id>\Running = 1`. O `RunningAppID` fica com valor antigo e não serve. O próprio SAO Utils (877280, Beta 786520) aparece como app em execução e precisa ser ignorado. `reg query HKCU\Software\Valve\Steam\Apps /s /v Running` leva ~130 ms e não depende do idioma.
- **Inicialização (como o Gerenciador de Tarefas):** o estado fica em `…\Explorer\StartupApproved\Run`, `Run32` e `StartupFolder`, no HKCU ou HKLM. O primeiro byte ímpar (03) significa desligado; o par (02 ou 06), ou a falta do valor, significa ligado. Os itens do HKCU podem ser mudados sem administrador.
- **Saúde sem administrador:** `Get-StorageReliabilityCounter` (temperatura, desgaste) exige administrador. `MSFT_PhysicalDisk` (`HealthStatus`, `OperationalStatus`) e o log System (`disk`, `Ntfs`, `storahci`, `stornvme`) funcionam como usuário comum. O `productState` do `root/SecurityCenter2` diz se o antivírus está ligado (byte do meio `0x10`/`0x11`) e atualizado (byte baixo `0x00`).
- **Propriedades que não podem ter esse nome num widget:** `data` (propriedade padrão do Item) e `on` (palavra usada em `Behavior on x`).

# Descobertas (11/12/2026): hub do coletor, sessões de jogo e Kit 0.3.0

- **Um `T.Data` NÃO é criado uma vez só:** com o Monitor de CPU e o de RAM no desktop rodavam **dois** coletores (iniciados com 2 s de diferença logo depois do SAO Utils abrir). O SAO Utils cria uma instância da fonte de dados para cada widget que a lê. Então a fonte de dados não serve para compartilhar um processo.
- **O que compartilha:** uma biblioteca JS com `.pragma library` é carregada uma vez por engine QML e vista por todos que a importam. O `util.js` ganhou um "hub" (`hubJoin`, `hubLeave`, `hubCheck`, `hubPublish`): cada widget tem um `CollectorClient.qml`, um deles é o dono e roda o coletor, e o hub repassa os quadros. **A confirmar no SAO Utils:** que todos os widgets estão na mesma engine (se não estiverem, cada um roda o seu, como antes; nada piora).
- O `Kit RAMScan` usa o mesmo truque no `kit.js` (`K.bus`) para a ação "Verificar a saúde do Windows agora" falar com o widget Saúde.
- **Jogo aberto, no coletor:** o C# lê `HKCU\Software\Valve\Steam\Apps\<id>\Running` direto pelo `Microsoft.Win32.Registry` (sem `reg.exe`), a cada 5 quadros (10 s). Ignora 877280/786520 (SAO Utils), 431960 (Wallpaper Engine) e 228980 (redistribuíveis da Steam).
- **Resumo da sessão:** a cada quadro com jogo aberto o coletor soma CPU, núcleo mais usado, GPU, VRAM, temperaturas e um ping para 1.1.1.1 (`Net.NetworkInformation.Ping`, 800 ms de limite). Ao fechar, classifica cada quadro (GPU ≥ 92% → GPU; GPU < 75% e núcleo ≥ 90% → CPU; VRAM ≥ 95% → VRAM; tudo abaixo de 60% → travado pelo jogo) e o gargalo é o que aparece em pelo menos 40% dos quadros. Só um coletor grava (mutex `Local\RAMScanSessions`).
- **PowerShell 5.1 e `ConvertFrom-Json`:** um array JSON sai como **um** objeto; `@(… | ConvertFrom-Json)` vira lista dentro de lista e o `ConvertTo-Json` grava `{"value":[…],"Count":…}`. Passar por `ForEach-Object { $_ }` desenrola.
- **Copiar para a área de transferência:** não há API no NERvGear; o widget roda `Set-Clipboard` num PowerShell escondido, com o texto em base64 UTF-16 dentro do script (os acentos chegam certos; o script continua ASCII).
- **Memória em espera:** `NtSetSystemInformation(80 = SystemMemoryListInformation, 4 = MemoryPurgeStandbyList)` depois de ligar o `SeProfileSingleProcessPrivilege`. Sem administrador volta `0xC0000061` (privilégio ausente), por isso a ação abre um PowerShell com `-Verb RunAs`.
- **Neste PC:** a pasta TEMP do usuário tinha 33 GB de arquivos com mais de 24 h (108 mil arquivos; medir leva ~22 s) e o C: estava com 18 GB livres.
