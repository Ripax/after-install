import QtQuick
import Quickshell
import Quickshell.Io

LockPhotoState {
    id: root

    property string directory: Quickshell.env("HOME") + "/Pictures/wallpapers"

    function refresh() {
        if (active && !scanProcess.running)
            scanProcess.running = true
    }

    onActiveChanged: {
        if (active)
            refresh()
        else if (scanProcess.running)
            scanProcess.running = false
    }

    Process {
        id: scanProcess
        command: ["python3", Quickshell.shellDir + "/services/lock-photos.py", root.directory]
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (!root.active)
                    return
                let result = []
                try { result = JSON.parse(text) } catch (error) {}
                if (!Array.isArray(result))
                    result = []
                const current = root.currentPhoto
                root.photos = result
                const nextIndex = result.indexOf(current)
                root.index = nextIndex >= 0 ? nextIndex : 0
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (root.active && (exitCode !== 0 || exitStatus !== 0)) {
                root.photos = []
                root.index = 0
            }
        }
    }

    Timer {
        interval: 300000
        running: root.active
        repeat: true
        onTriggered: root.refresh()
    }
}