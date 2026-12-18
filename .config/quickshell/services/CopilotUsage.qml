import QtQuick
import Quickshell
import Quickshell.Io

CopilotUsageState {
    id: service

    readonly property string scriptPath: Quickshell.env("HOME") + "/tools/python/copilot_usage"

    function refresh() {
        if (!enabled || usageProcess.running) return
        checking = true
        usageProcess.running = true
    }

    Process {
        id: usageProcess
        command: ["python3", service.scriptPath, "--compact"]
        stdout: StdioCollector { id: output; waitForEnd: true }
        onExited: function(exitCode) { service.acceptResult(output.text, exitCode) }
    }

    Timer {
        interval: 300000
        running: service.enabled
        repeat: true
        triggeredOnStart: true
        onTriggered: service.refresh()
    }
}