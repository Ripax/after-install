import QtQuick

Item {
    property string newsUrl: ""
    property string goldUrl: ""
    property string stockUrl: ""
    property var snapshots: ({})
    property var failures: ({})
    property double now: Date.now()

    function status(name, maxAge) {
        const snapshot = snapshots[name]
        if (!snapshot)
            return failures[name] ? "OFFLINE" : "LOADING"
        if (failures[name])
            return "OFFLINE - CACHED"
        const sourceTime = Date.parse(snapshot.asOf)
        if (!isFinite(sourceTime) || now - sourceTime > maxAge || sourceTime - now > 300000)
            return "STALE"
        return "UPDATED"
    }

    function timeText(value) {
        const date = new Date(value)
        return isNaN(date.getTime()) ? "Time unavailable" : Qt.formatDateTime(date, "MMM d, yyyy HH:mm") + " local"
    }
}