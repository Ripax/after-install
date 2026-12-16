import QtQuick
import Quickshell
import Quickshell.Io

LockDashboardState {
    id: root

    property bool active: false
    property bool refreshPending: false
    readonly property string scriptPath: Quickshell.shellDir + "/services/lock-dashboard.py"

    function refresh() {
        if (!active)
            return
        if (fetchProcess.running) {
            refreshPending = true
            return
        }
        fetchProcess.payload = JSON.stringify({ news: newsUrl, gold: goldUrl, stock: stockUrl })
        fetchProcess.stdinEnabled = true
        fetchProcess.running = true
    }

    function sourceChanged(name) {
        const nextSnapshots = Object.assign({}, snapshots)
        const nextFailures = Object.assign({}, failures)
        delete nextSnapshots[name]
        delete nextFailures[name]
        snapshots = nextSnapshots
        failures = nextFailures
        refresh()
    }

    onNewsUrlChanged: sourceChanged("news")
    onGoldUrlChanged: sourceChanged("gold")
    onStockUrlChanged: sourceChanged("stock")
    onActiveChanged: {
        if (active) {
            now = Date.now()
            refresh()
        } else {
            refreshPending = false
            if (fetchProcess.running)
                fetchProcess.running = false
        }
    }

    Process {
        id: fetchProcess
        property string payload: ""
        command: ["python3", root.scriptPath]
        onStarted: { write(payload); stdinEnabled = false }
        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: {
                if (!root.active || root.refreshPending)
                    return
                let result = ({})
                try { result = JSON.parse(text) } catch (error) {}
                const nextSnapshots = Object.assign({}, root.snapshots)
                const nextFailures = ({})
                for (const name of ["stock", "gold", "usd", "news"]) {
                    if (result[name] && result[name].ok && result[name].data) {
                        nextSnapshots[name] = result[name].data
                        nextFailures[name] = false
                    } else {
                        nextFailures[name] = true
                    }
                }
                root.now = Date.now()
                root.snapshots = nextSnapshots
                root.failures = nextFailures
            }
        }
        onExited: function(exitCode, exitStatus) {
            if (root.active && root.refreshPending) {
                root.refreshPending = false
                Qt.callLater(root.refresh)
                return
            }
            if (root.active && (exitCode !== 0 || exitStatus !== 0))
                root.failures = { stock: true, gold: true, usd: true, news: true }
        }
    }

    Timer {
        interval: 300000
        running: root.active
        repeat: true
        onTriggered: root.refresh()
    }

    Timer {
        interval: 60000
        running: root.active
        repeat: true
        onTriggered: root.now = Date.now()
    }
}