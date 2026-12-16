//@ pragma UseQApplication

import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick
import "core"
import "app_launcher"
import "lock_screen"
import "panels" as SharedPanels
import "services" as SharedServices

ShellRoot {
    id: root
    property bool windowRestorePending: false

    Process {
        id: windowRestore
        command: ["python3", Quickshell.env("HOME") + "/.config/quickshell/services/window-settings.py", "restore"]
        running: true
        stderr: StdioCollector { id: windowRestoreError; waitForEnd: true }
        onExited: function(code) {
            if (code !== 0) console.warn("Window settings restore failed: " + windowRestoreError.text.trim())
            if (root.windowRestorePending) {
                root.windowRestorePending = false
                windowRestore.running = true
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "configreloaded") return
            if (windowRestore.running) root.windowRestorePending = true
            else windowRestore.running = true
        }
    }

    IpcHandler {
        target: "shell"
        function reload(): void {
            if (!LockScreenState.locked && !lockScreen.closing)
                Quickshell.reload(false)
        }
    }

    Item {
        id: shellHost
        readonly property var activeItem: bar
        readonly property var settingsWindow: settingsPanel
        readonly property bool ready: bar.ready
        readonly property string phase: ready ? "active" : "loading"

        function openSettings() { settingsPanel.open() }

        VariantRoot {
            id: bar
            variantHost: shellHost
            lockWeatherActive: lockScreen.weatherActive
        }
    }

    IpcRouter {
        variantHost: shellHost
    }

    SharedPanels.SettingsPanel {
        id: settingsPanel
        variantHost: shellHost
    }

    AppLauncher {
        id: appLauncher
    }

    LockScreen {
        id: lockScreen
        lockSettings: bar.settingsTheme
        weatherData: bar.weatherData
        notificationData: bar.notificationData
    }
}
