import QtQuick
import "../services"

Item {
    NotificationBackend {
        onKindChanged: {
            if (kind === "swaync" && owner !== "" && count >= 0)
                Qt.quit()
            else if (kind !== "")
                Qt.exit(1)
        }
    }

    Timer {
        interval: 4000
        running: true
        onTriggered: Qt.exit(1)
    }
}