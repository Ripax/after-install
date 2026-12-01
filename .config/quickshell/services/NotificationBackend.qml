import QtQuick
import Quickshell.Io

Item {
    id: backend

    width: 0
    height: 0

    property string kind: ""
    property string owner: ""
    property int count: 0

    function refresh() {
        if (!probe.running) probe.running = true
    }

    function toggleCenter() {
        if (kind !== "swaync" || owner === "" || toggle.running) return
        toggle.command = ["busctl", "--user", "--auto-start=no", "call", owner,
                          "/org/erikreider/swaync/cc", "org.erikreider.swaync.cc", "ToggleVisibility"]
        toggle.running = true
    }

    Process {
        id: probe
        command: ["bash", "-c", "owner=$(busctl --user --auto-start=no --json=short call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetNameOwner s org.freedesktop.Notifications 2>/dev/null | jq -er '.data[0]') || exit 1; name=$(busctl --user --auto-start=no --json=short call \"$owner\" /org/freedesktop/Notifications org.freedesktop.Notifications GetServerInformation 2>/dev/null | jq -er '.data[0]') || exit 1; count=0; if [ \"$name\" = SwayNotificationCenter ]; then count=$(busctl --user --auto-start=no --json=short call \"$owner\" /org/erikreider/swaync/cc org.erikreider.swaync.cc NotificationCount 2>/dev/null | jq -er '.data[0]') || exit 1; fi; jq -cn --arg owner \"$owner\" --arg name \"$name\" --argjson count \"$count\" '{owner:$owner,name:$name,count:$count}'"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let result = JSON.parse(text)
                    backend.owner = result.owner
                    backend.count = result.count
                    backend.kind = result.name === "SwayNotificationCenter" ? "swaync"
                        : result.name.toLowerCase() === "mako" ? "mako" : ""
                } catch (error) {
                    backend.owner = ""
                    backend.kind = ""
                }
            }
        }
    }

    Process {
        id: toggle
        onExited: backend.refresh()
    }

    Timer {
        interval: 10000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: backend.refresh()
    }
}