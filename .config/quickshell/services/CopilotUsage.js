function parseUsage(text) {
    var data
    try {
        data = JSON.parse(text)
    } catch (error) {
        return null
    }
    if (!data || data.success !== true || !Array.isArray(data.usage)) return null
    for (var index = 0; index < data.usage.length; index++) {
        var item = data.usage[index]
        if (!item || item.name !== "premium_interactions") continue
        return {
            used: numberOrNull(item.used),
            limit: numberOrNull(item.limit),
            remaining: numberOrNull(item.remaining),
            remainingPercentage: numberOrNull(item.remaining_percentage),
            unlimited: item.unlimited === true,
            resetDate: typeof item.reset_date === "string" ? item.reset_date : ""
        }
    }
    return null
}

function numberOrNull(value) {
    return typeof value === "number" && isFinite(value) ? value : null
}