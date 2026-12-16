import QtQuick

QtObject {
    id: root

    property bool loaded: false
    property var draft: null
    property string message: ""
    property bool failed: false
    property bool saving: false
    property int revision: 0
    property int savingRevision: 0
    property string savedValue: ""
    property string pendingValue: ""
    property int debounceInterval: 350
    signal saveRequested(var value)

    property Timer debounce: Timer {
        interval: root.debounceInterval
        onTriggered: root.flush()
    }

    function initialize(value) {
        if (loaded) return
        draft = value
        savedValue = JSON.stringify(value)
        loaded = true
        message = ""
        failed = false
    }

    function classError(value) {
        const pattern = /^[A-Za-z0-9][A-Za-z0-9_.-]*(?:\*[A-Za-z0-9_.-]*)*$/
        for (const key of ["opacity_classes", "blur_classes"]) {
            const items = value[key]
            if (!Array.isArray(items) || items.length > 100 || items.some(function(item) {
                return typeof item !== "string" || item.length > 128 || !pattern.test(item)
            }))
                return (key === "opacity_classes" ? "Transparency" : "Blur") + " classes accept class names and * wildcards only (up to 100 entries, 128 characters each)."
        }
        return ""
    }

    function update(value) {
        if (!loaded) return
        revision++
        draft = value
        debounce.stop()
        pendingValue = ""
        const error = classError(value)
        if (error) {
            failed = true
            message = error
            return
        }
        failed = false
        message = ""
        pendingValue = JSON.stringify(value)
        debounce.restart()
    }

    function flush() {
        if (!pendingValue || saving) return
        if (pendingValue === savedValue) {
            pendingValue = ""
            return
        }
        const value = pendingValue
        pendingValue = ""
        saving = true
        savingRevision = revision
        saveRequested(JSON.parse(value))
    }

    function complete(value, error) {
        if (!saving) return
        saving = false
        if (!error) savedValue = JSON.stringify(value)
        else savedValue = ""
        if (savingRevision === revision) {
            failed = error !== ""
            message = error || "Window settings applied and saved."
        }
        if (pendingValue && !debounce.running) flush()
    }
}