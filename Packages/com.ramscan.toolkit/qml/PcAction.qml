import NERvGear 1.0 as NVG
import NERvGear.Preferences 1.0
import NERvGear.Templates 1.0 as T

// Action "Ações do PC": shortcuts for the launcher menu, Quick Launch and Quick Menu widgets.
T.Action {
    id: thiz

    // Programs that must never be closed by the "close program" command.
    readonly property var _protected: [ "system", "registry", "smss.exe", "csrss.exe", "wininit.exe", "winlogon.exe",
                                        "services.exe", "lsass.exe", "svchost.exe", "dwm.exe", "explorer.exe",
                                        "sao utils.exe", "fontdrvhost.exe" ]

    readonly property var _actions: [
        { label: "Gerenciador de Tarefas", run: () => NVG.SystemCall.execute("taskmgr", "") },
        { label: "Monitor de Recursos", run: () => NVG.SystemCall.execute("resmon", "") },
        { label: "Reiniciar o Windows Explorer (barra de tarefas travada)",
          run: () => NVG.SystemCall.execute("cmd", "/c taskkill /f /im explorer.exe & start explorer.exe") },
        { label: "Limpar cache de DNS (internet estranha)", run: () => NVG.SystemCall.execute("ipconfig", "/flushdns") },
        { label: "Energia: Alto desempenho (jogar)", run: () => NVG.SystemCall.execute("powercfg", "/setactive SCHEME_MIN") },
        { label: "Energia: Equilibrado (dia a dia)", run: () => NVG.SystemCall.execute("powercfg", "/setactive SCHEME_BALANCED") },
        { label: "Limpeza de Disco", run: () => NVG.SystemCall.execute("cleanmgr", "") },
        { label: "Configurações de armazenamento", run: () => NVG.SystemCall.execute("explorer", "ms-settings:storagesense") },
        { label: "Encerrar programa (nome do .exe)", arg: "Programa, ex.: chrome.exe", run: closeProgram },
        { label: "Abrir jogo da Steam (AppID)", arg: "AppID, ex.: 12210", run: launchSteam }
    ]

    title: "Ações do PC (RAMScan)"
    description: "Atalhos do Windows: gerenciador de tarefas, plano de energia, DNS, encerrar programa, abrir jogo da Steam"

    function closeProgram(arg) {
        let name = String(arg || "").trim().replace(/"/g, "");
        if (!name)
            return false;
        if (name.toLowerCase().slice(-4) !== ".exe")
            name += ".exe";
        if (_protected.indexOf(name.toLowerCase()) >= 0) {
            console.warn("programa protegido:", name);
            return false;
        }
        NVG.SystemCall.execute("taskkill", "/IM \"" + name + "\"");
        return true;
    }

    function launchSteam(arg) {
        const id = String(arg || "").replace(/[^0-9]/g, "");
        if (!id)
            return false;
        NVG.SystemCall.execute("explorer", "steam://rungameid/" + id);
        return true;
    }

    execute: function () {
        return new Promise(function (resolve, reject) {
            const cfg = thiz.configuration || {};
            const a = thiz._actions[Number(cfg.command) || 0];
            try {
                if (a && a.run(cfg.arg) !== false)
                    return resolve();
            } catch (err) {
                console.warn("Ações do PC:", err);
            }
            reject();
        });
    }

    preference: PreferenceGroup {
        SelectPreference {
            id: pCommand
            name: "command"
            label: "Ação"
            model: thiz._actions.map(a => a.label)
            defaultValue: 0
        }

        TextFieldPreference {
            name: "arg"
            label: "Parâmetro"
            hint: thiz._actions[pCommand.value]?.arg ?? ""
            visible: !!thiz._actions[pCommand.value]?.arg
        }
    }
}
