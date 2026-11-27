pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    property bool launcherVisible: false
    property var recentIds: []
    property bool recentIdsLoaded: false
    property var pendingRecentLaunches: []
    property bool pendingRecentClear: false

    property var _recentIdsFile: FileView {
        id: recentIdsFile
        path: Quickshell.statePath("app-launcher-recents.json")
        atomicWrites: true
        blockWrites: true
        printErrors: false
        onLoaded: root.finishRecentIdsLoad()
        onLoadFailed: root.finishRecentIdsLoad()
    }

    function finishRecentIdsLoad() {
        if (recentIdsLoaded) return

        try {
            var parsed = JSON.parse(String(recentIdsFile.text() || "[]"))
            if (Array.isArray(parsed)) recentIds = parsed
        } catch (e) {}

        recentIdsLoaded = true
        if (pendingRecentClear) {
            pendingRecentClear = false
            pendingRecentLaunches = []
            recentIds = []
            recentIdsFile.setText("[]\n")
            return
        }

        var queuedLaunches = pendingRecentLaunches
        pendingRecentLaunches = []
        for (var i = 0; i < queuedLaunches.length; i++)
            recordLaunch(queuedLaunches[i])
    }

    function toggle() { launcherVisible = !launcherVisible }
    function show()   { launcherVisible = true }
    function hide()   { launcherVisible = false }

    function recordLaunch(id) {
        if (!recentIdsLoaded) {
            pendingRecentLaunches.push(id)
            return
        }

        var list = recentIds.slice()
        var idx  = list.indexOf(id)
        if (idx !== -1) list.splice(idx, 1)
        list.unshift(id)
        if (list.length > 12) list = list.slice(0, 12)
        recentIds = list
        recentIdsFile.setText(JSON.stringify(list) + "\n")
    }

    function clearRecents() {
        if (!recentIdsLoaded) {
            pendingRecentClear = true
            pendingRecentLaunches = []
            return
        }

        recentIds = []
        recentIdsFile.setText("[]\n")
    }
}
