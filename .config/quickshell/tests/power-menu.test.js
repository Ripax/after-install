const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const root = path.join(__dirname, "..")
const read = file => fs.readFileSync(path.join(root, file), "utf8")
const theme = read("Theme.qml")
const variant = read("VariantRoot.qml")
const router = read("core/IpcRouter.qml")

assert.match(router, /function close\(\): void \{ router\.invoke\("closePowerMenu"\) \}/)
assert.match(router, /function isOpen\(\): bool \{\s*return router\.canDispatch\(\) && router\.variantHost\.activeItem\.powerMenuIsOpen\(\)/)
const ipcContext = vm.createContext({ theme: { powerMenuVisible: true } })
vm.runInContext(variant.slice(variant.indexOf("    function powerMenuIsOpen()"), variant.indexOf("    Connections {", variant.indexOf("    function powerMenuIsOpen()"))), ipcContext)
assert.equal(ipcContext.powerMenuIsOpen(), true)
ipcContext.closePowerMenu()
assert.equal(ipcContext.powerMenuIsOpen(), false)
ipcContext.closePowerMenu()
assert.equal(ipcContext.powerMenuIsOpen(), false)

assert.match(theme, /anyPopupVisible:[\s\S]*?\|\| powerMenuVisible/)
assert.match(theme, /property bool powerMenuVisible: false/)
assert.match(theme, /onPowerMenuVisibleChanged: popupOpened\("powerMenuVisible"\)/)
const context = vm.createContext({
    _closingPopups: false,
    powerMenuVisible: true,
    controlVisible: true,
    hideTooltip() {}
})
vm.runInContext(theme.slice(theme.indexOf("    function closePopups(except)"), theme.indexOf("    function openImagePicker(")), context)
context.closePopups("powerMenuVisible")
assert.equal(context.powerMenuVisible, true)
assert.equal(context.controlVisible, false)
context.closePopups()
assert.equal(context.powerMenuVisible, false)

const menu = read("panels/PowerMenu.qml")
assert.match(menu, /screen: root\.activePopupScreen/)
assert.match(menu, /WlrLayershell\.layer: WlrLayer\.Overlay/)
assert.match(menu, /visible: presented && root\.powerMenuVisible/)
assert.match(menu, /anchors\.centerIn: parent/)
assert.match(menu, /event\.key === Qt\.Key_Escape/)
assert.match(menu, /if \(menu\.confirmSelected\) menu\.confirmAction\(\)/)
assert.match(menu, /else menu\.pendingIndex = -1/)
const actions = vm.runInNewContext(menu.slice(menu.indexOf("[", menu.indexOf("readonly property var actions:")), menu.indexOf("\n    ]", menu.indexOf("readonly property var actions:")) + 6))
const commands = []
let locks = 0
const menuContext = vm.createContext({
    actions,
    selectedIndex: -1,
    pendingIndex: -1,
    confirmSelected: false,
    root: { powerMenuVisible: true },
    LockScreenState: { lock() { locks++ } },
    Quickshell: { execDetached(command) { commands.push(Array.from(command)) } }
})
vm.runInContext(menu.slice(menu.indexOf("    function resetSelection()"), menu.indexOf("    Connections {")), menuContext)
menuContext.activate(-1)
assert.equal(locks, 0)
assert.deepEqual(commands, [])
menuContext.navigate(1)
assert.equal(menuContext.selectedIndex, 0)
menuContext.activate(0)
assert.equal(locks, 1)
assert.equal(menuContext.root.powerMenuVisible, false)
for (const [index, command] of [[1, "suspend"], [2, "reboot"], [3, "poweroff"]]) {
    menuContext.root.powerMenuVisible = true
    menuContext.resetSelection()
    menuContext.activate(index)
    assert.equal(menuContext.pendingIndex, index)
    assert.equal(menuContext.confirmSelected, false)
    assert.equal(menuContext.root.powerMenuVisible, true)
    assert.equal(commands.length, index - 1)
    menuContext.navigate(1)
    assert.equal(menuContext.confirmSelected, true)
    menuContext.confirmAction()
    assert.equal(menuContext.root.powerMenuVisible, false)
    assert.deepEqual(commands[index - 1], ["systemctl", command])
}
menuContext.resetSelection()
assert.equal(menuContext.selectedIndex, -1)
assert.equal(menuContext.pendingIndex, -1)
assert.equal(menuContext.confirmSelected, false)

const callbacks = []
let focusCount = 0
const presentationContext = vm.createContext({
    menu: {
        root: { powerMenuVisible: true },
        presented: false,
        presentationSerial: 0,
        resetSelection() {}
    },
    Qt: { callLater(callback) { callbacks.push(callback) } },
    card: { forceActiveFocus() { focusCount++ } }
})
const connectionStart = menu.indexOf("        function onPowerMenuVisibleChanged()")
vm.runInContext(menu.slice(connectionStart, menu.indexOf("\n    }\n\n    MouseArea", connectionStart)), presentationContext)
presentationContext.onPowerMenuVisibleChanged()
presentationContext.menu.root.powerMenuVisible = false
presentationContext.onPowerMenuVisibleChanged()
presentationContext.menu.root.powerMenuVisible = true
presentationContext.onPowerMenuVisibleChanged()
callbacks[0]()
assert.equal(presentationContext.menu.presented, false)
assert.equal(focusCount, 0)
callbacks[1]()
assert.equal(presentationContext.menu.presented, true)
assert.equal(focusCount, 1)

process.stdout.write("Power menu popup state and safe action checks passed\n")