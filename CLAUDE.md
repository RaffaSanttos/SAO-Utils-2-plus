# Contexto para o Claude Code

Projeto: widget "Monitor de RAM" para o SAO Utils 2 (QML/NERvGear). O usuário escreve em português, então responda em português.

- Leia `README.md` e `notes/descobertas.md` antes de mexer: lá estão as APIs do NERvGear que já foram descobertas e os dois vazamentos de memória investigados.
- O repositório é a raiz da pasta `SAO Utils 2`; o `.gitignore` deixa de fora o programa. Fonte: `Dev/com.ramscan.widget.monitor/`, igual à cópia instalada `Packages/com.ramscan.widget.monitor/`. A cada mudança:
  - suba a `version` no `package.json`, salvo em UTF-8 **sem BOM**;
  - gere o `.nvg` com `tools/build-nvg.ps1`.
- Edite a cópia em `Packages/` (é a que o SAO Utils carrega), copie para `Dev/` e peça para o usuário **reiniciar o SAO Utils**. Não feche nem mate o SAO Utils por conta própria.
- Para medir vazamentos, use `tools/sample-memory.ps1` em segundo plano e peça para o usuário alternar o modo em "Teste de memória (coleta)".
- Scripts PowerShell 5.1 com acentos precisam de UTF-8 **com** BOM.
- Evite regex com lookahead no QML. Use um número como model nos `Repeater` (e não um array JS).
- Não abra janelas próprias (`NVG.Window`) para avisos: elas custam centenas de MB. Use `NVG.SystemCall.messageBox`.
