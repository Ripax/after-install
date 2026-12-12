//@ pragma UseQApplication

import Quickshell
import QtQuick
import "core"
import "app_launcher"
import "lock_screen"
import "panels" as SharedPanels
import "services" as SharedServices

ShellRoot {
    id: root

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
    }
}
