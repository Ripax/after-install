function defaults(kind, showAvatar) {
    var ids = kind === "auth" ? ["clock", "password"] : ["news", "gold", "usd"] // other kinds have no default ids "stock", "gold", "usd", "news"
    return ids.map(function(id) {
        return { id: id, visible: id !== "avatar" || showAvatar !== false }
    }).concat(kind === "auth" ? [] : [
        { id: "stock", visible: false },
        { id: "calendar", visible: false },
        { id: "cpu", visible: false },
        { id: "memory", visible: false },
        { id: "power", visible: false },
        { id: "weather", visible: true },
        { id: "player", visible: false },
        { id: "notification", visible: true }
    ])
}

function normalize(kind, input, showAvatar) {
    var fallback = defaults(kind, showAvatar)
    var result = []
    if (Array.isArray(input)) {
        input.forEach(function(entry) {
            if (!entry || typeof entry.id !== "string") return
            var known = fallback.find(function(item) { return item.id === entry.id })
            if (!known || result.some(function(item) { return item.id === entry.id })) return
            var item = { id: entry.id, visible: entry.id === "password" ? true :
                typeof entry.visible === "boolean" ? entry.visible : known.visible }
            if (kind === "widgets" && typeof entry.x === "number" && isFinite(entry.x)
                    && typeof entry.y === "number" && isFinite(entry.y)) {
                item.x = Math.max(0, Math.min(1, entry.x))
                item.y = Math.max(0, Math.min(1, entry.y))
            }
            if (kind === "widgets" && typeof entry.width === "number" && isFinite(entry.width)
                    && typeof entry.height === "number" && isFinite(entry.height)) {
                item.width = Math.max(0.01, Math.min(1, entry.width))
                item.height = Math.max(0.01, Math.min(1, entry.height))
            }
            result.push(item)
        })
    }
    fallback.forEach(function(item) {
        if (!result.some(function(existing) { return existing.id === item.id })) result.push(item)
    })
    return result
}

function move(items, from, to) {
    var result = items.slice()
    if (from < 0 || from >= result.length || to < 0 || to >= result.length || from === to) return result
    result.splice(to, 0, result.splice(from, 1)[0])
    return result
}

function setVisible(items, id, visible) {
    return items.map(function(item) {
        var result = { id: item.id, visible: item.id === "password" ? true : item.id === id ? visible : item.visible }
        if (typeof item.x === "number" && typeof item.y === "number") {
            result.x = item.x
            result.y = item.y
        }
        if (typeof item.width === "number" && typeof item.height === "number") {
            result.width = item.width
            result.height = item.height
        }
        return result
    })
}

function setPosition(items, id, x, y) {
    return items.map(function(item) {
        if (item.id !== id) return item
        var result = Object.assign({}, item)
        result.x = Math.max(0, Math.min(1, x))
        result.y = Math.max(0, Math.min(1, y))
        return result
    })
}

function setSize(items, id, width, height) {
    return items.map(function(item) {
        if (item.id !== id) return item
        var result = Object.assign({}, item)
        result.width = Math.max(0.01, Math.min(1, width))
        result.height = Math.max(0.01, Math.min(1, height))
        return result
    })
}

function grid(items, width, height, hideNotification) {
    width = Math.max(0, width)
    height = Math.max(0, height)
    var screenHeight = height
    var visible = items.filter(function(item) {
        return item.visible && !(hideNotification && item.id === "notification")
    })
    if (!visible.length) return {}
    var margin = Math.min(24, width / 8, height / 8)
    var gap = Math.min(16, width / 20, height / 20)
    var columns = Math.min(visible.length, Math.max(1, Math.floor((width - 2 * margin + gap) / (240 + gap))))
    var rows = Math.ceil(visible.length / columns)
    height = Math.max(height, 2 * margin + rows * 100 + gap * (rows - 1))
    var cellWidth = Math.max(0, (width - 2 * margin - gap * (columns - 1)) / columns)
    var cellHeight = Math.max(0, (height - 2 * margin - gap * (rows - 1)) / rows)
    var result = {}
    visible.forEach(function(item, index) {
        result[item.id] = {
            x: margin + (index % columns) * (cellWidth + gap),
            y: margin + Math.floor(index / columns) * (cellHeight + gap),
            width: Math.min(cellWidth, typeof item.width === "number" ? item.width * width : cellWidth),
            height: Math.min(cellHeight, typeof item.height === "number" ? item.height * screenHeight : cellHeight)
        }
    })
    return result
}