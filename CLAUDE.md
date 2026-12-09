# Contexto para o Claude Code

Projeto: extensões para o SAO Utils 2 (QML/NERvGear): os widgets "Monitor de RAM" e "Monitor de CPU" (`com.ramscan.widget.monitor`) e o "Kit RAMScan" (`com.ramscan.toolkit`: jogos da Steam, rede e disco, Pomodoro, fonte de dados, ações, preset de Barra de HP). O usuário escreve em português, então responda em português.

- Leia `README.md` e `notes/descobertas.md` antes de mexer: lá estão as APIs do NERvGear que já foram descobertas e os dois vazamentos de memória investigados.
- O repositório é a raiz da pasta `SAO Utils 2`; o `.gitignore` deixa de fora o programa. Fonte: `Dev/<pacote>/`, igual à cópia instalada `Packages/<pacote>/`, para cada um dos dois pacotes. A cada mudança:
  - suba a `version` no `package.json`, salvo em UTF-8 **sem BOM**;
  - gere o `.nvg` com `tools/build-nvg.ps1`.
- Edite a cópia em `Packages/` (é a que o SAO Utils carrega), copie para `Dev/` e peça para o usuário **reiniciar o SAO Utils**. Não feche nem mate o SAO Utils por conta própria.
- Para medir vazamentos, use `tools/sample-memory.ps1` em segundo plano e peça para o usuário alternar o modo em "Teste de memória (coleta)".
- Scripts PowerShell 5.1 com acentos precisam de UTF-8 **com** BOM.
- Evite regex com lookahead no QML. Use um número como model nos `Repeater` (e não um array JS).
- Não abra janelas próprias (`NVG.Window`) para avisos: elas custam centenas de MB. Use `NVG.SystemCall.messageBox`.
- Para rodar um programa e ler a saída, use a fonte `custom-command` (veja `kit.js`: `command()` e `powershell()`). Scripts PowerShell vão por `-EncodedCommand`, só em ASCII, com a saída entre `@@BEGIN` e `@@END`. Teste os scripts no terminal com node + powershell antes de pedir para reiniciar.
- No Bash deste ambiente, barras invertidas duplas dentro de heredoc chegam pela metade: escreva arquivos com barra invertida pelo Write/Edit.
- Erros de QML: com `LogFile=true` em `Configs/NERvGear.ini` (já ligado), o SAO Utils grava em `Dumps/SAO Utils.EXE/debug.log`. Não reuse nomes do widget base: `left` é FINAL ("Cannot override FINAL property").
