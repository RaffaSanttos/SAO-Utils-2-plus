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
