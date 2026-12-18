import QtQuick
import "CopilotUsage.js" as CopilotParser

Item {
    id: state
    width: 0
    height: 0

    property var quota: null
    property bool fresh: false
    property bool checking: false

    function acceptResult(text, exitCode) {
        var parsed = exitCode === 0 ? CopilotParser.parseUsage(text) : null
        checking = false
        fresh = parsed !== null
        if (parsed !== null) quota = parsed
    }

    function valueText(value) {
        return value === null || value === undefined ? "Unavailable" : String(value)
    }

    readonly property int usedPercentage: {
        if (!quota) return 0
        var remaining = quota.remainingPercentage
        if (remaining === null && quota.limit > 0 && quota.used !== null)
            remaining = 100 - quota.used / quota.limit * 100
        return remaining === null ? 0 : Math.max(0, Math.min(100, Math.round(100 - remaining)))
    }
    readonly property bool hasPercentage: quota !== null && !quota.unlimited
        && (quota.remainingPercentage !== null || (quota.limit > 0 && quota.used !== null))
}