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
