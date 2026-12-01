const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")
const { spawnSync } = require("node:child_process")

const root = path.join(__dirname, "..")
const panels = ["panels/NotificationPanel.qml", "variants/V2/panels/NotificationPanel.qml"]

for (const file of panels) {
    const source = fs.readFileSync(path.join(root, file), "utf8")
    const merge = source.slice(source.indexOf("    function merge("), source.indexOf("    Process { id: actionProc"))
    const dismissOne = source.slice(source.indexOf("    function dismissOne("), source.indexOf("    function openNotification("))
    const panel = {
        sessionToken: "", generation: 0, seq: 0, recent: [], dismissed: {},
        saveCache() {}, runMako() {}
    }
    const context = vm.createContext({ notifPanel: panel })
    vm.runInContext(merge + dismissOne, context)

    context.merge("session-a", Array.from({ length: 75 }, (_, index) => ({
        id: index + 1, summary: "Notification " + (index + 1)
    })), [])
    assert.equal(panel.recent.length, 75, file + " retains more than 50 notifications")
    context.merge("session-a", [], [])
    assert.equal(panel.recent.length, 75, file + " retains expired notifications")

    context.dismissOne(panel.recent[0])
    context.merge("session-a", [], [{ id: 75, summary: "Notification 75" }])
    assert.equal(panel.recent.filter(entry => !panel.dismissed[entry.key]).length, 74)

    context.dismissAll()
    context.merge("session-a", [], [])
    context.merge("session-a", [], [{ id: 1, summary: "Old notification" }])
    assert.equal(panel.recent.filter(entry => !panel.dismissed[entry.key]).length, 0)
    context.merge("session-a", [{ id: 76, summary: "New notification" }], [])
    assert.equal(panel.recent.filter(entry => !panel.dismissed[entry.key]).length, 1)
    context.merge("session-b", [{ id: 1, summary: "Reused ID" }], [])
    assert.equal(panel.recent.filter(entry => !panel.dismissed[entry.key]).length, 2)

    const handler = source.slice(source.indexOf("        function onNotifVisibleChanged()"),
        source.indexOf("\n    }\n\n    Binding"))
    const theme = { notifVisible: true }
    const backend = { kind: "swaync", toggles: 0, toggleCenter() { this.toggles++ } }
    const routing = vm.createContext({ root: theme, notificationBackend: backend })
    vm.runInContext(handler, routing)
    routing.onNotifVisibleChanged()
    assert.equal(theme.notifVisible, false)
    assert.equal(backend.toggles, 1)
    theme.notifVisible = true
    backend.kind = "mako"
    routing.onNotifVisibleChanged()
    assert.equal(theme.notifVisible, true)
    assert.equal(backend.toggles, 1)
    process.stdout.write(file + ": retention and dismissal passed\n")
}

const service = fs.readFileSync(path.join(root, "services/NotificationBackend.qml"), "utf8")
const commandLine = service.split("\n").find(line => line.trim().startsWith('command: ["bash"'))
const command = vm.runInNewContext(commandLine.trim().slice("command: ".length))
const mock = `
busctl() {
    case "$*" in
        *GetNameOwner*) [ "$TEST_SERVER" != missing ] || return 1; printf '%s\n' '{"data":[":1.123"]}' ;;
        *GetServerInformation*) printf '{"data":["%s"]}\n' "$TEST_SERVER" ;;
        *NotificationCount*) printf '%s\n' '{"data":[42]}' ;;
        *) return 1 ;;
    esac
}
`

for (const name of ["SwayNotificationCenter", "mako", "OtherDaemon"]) {
    const result = spawnSync(command[0], ["-c", mock + command[2]], {
        encoding: "utf8", env: { ...process.env, TEST_SERVER: name }
    })
    assert.equal(result.status, 0, result.stderr)
    const data = JSON.parse(result.stdout)
    assert.equal(data.owner, ":1.123")
    assert.equal(data.name, name)
    assert.equal(data.count, name === "SwayNotificationCenter" ? 42 : 0)
}
const missing = spawnSync(command[0], ["-c", mock + command[2]], {
    encoding: "utf8", env: { ...process.env, TEST_SERVER: "missing" }
})
assert.notEqual(missing.status, 0)
process.stdout.write("Notification backend: daemon probes passed\n")