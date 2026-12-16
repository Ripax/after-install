import QtQuick
import Quickshell
import Quickshell.Io

LockPhotoState {
    id: root

    property string directory: Quickshell.env("HOME") + "/Pictures/wallpapers"
    property bool rescanPending: false

    function refresh() {
        if (!active)
            return
        if (scanProcess.running)
            rescanPending = true
        else {
            scanProcess.payload = JSON.stringify({ directory: directory })
            scanProcess.stdinEnabled = true
            scanProcess.running = true
        }
    }

    onDirectoryChanged: {
        photos = []
        index = 0
        if (active && scanProcess.running)
            rescanPending = true
        else
            refresh()
    }

    onActiveChanged: {
        if (active)
            refresh()
        else {
            rescanPending = false
            if (scanProcess.running)
                scanProcess.running = false
        }
    }

    Process {
        id: scanProcess
        property string payload: ""
        command: ["python3", Quickshell.shellDir + "/services/lock-photos.py"]
        onStarted: { write(payload); stdinEnabled = false }
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (!root.active || root.rescanPending)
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
            if (root.active && root.rescanPending) {
                root.rescanPending = false
                Qt.callLater(root.refresh)
                return
            }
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