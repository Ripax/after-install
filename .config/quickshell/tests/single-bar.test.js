const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")
const { spawnSync } = require("node:child_process")

const root = path.join(__dirname, "..")
const read = file => fs.readFileSync(path.join(root, file), "utf8")
const shell = read("shell.qml")
const router = read("core/IpcRouter.qml")
const variant = read("VariantRoot.qml")
const settings = read("panels/SettingsPanel.qml")
const control = read("panels/ControlPanel.qml")
const updater = read("bin/qs-shell-apply-update.sh")

assert.match(shell, /VariantRoot\s*\{/)
assert.doesNotMatch(shell, /StateService|VariantHost|variants\//)
assert.equal(fs.existsSync(path.join(root, "variants")), false)
assert.doesNotMatch(control, /label: "(?:Reload|V\d+)"|Quickshell\.reload|requestSwitch/)
assert.doesNotMatch(router, /function activate\(/)
for (const target of ["lifecycle", "layout", "controlpanel", "settings", "system-update", "reactor", "theme", "picker"])
    assert.ok(router.includes(`target: "${target}"`), `${target} IPC remains available`)
assert.match(router, /target: "controlpanel"\s+function toggle\(\): void \{ router\.invoke\("toggleControlPanel"\) \}/)
const toggleControlPanel = variant.match(/function toggleControlPanel\(\) \{[^}]*\}/)
assert.ok(toggleControlPanel)
const controlContext = vm.createContext({ theme: { controlVisible: false } })
vm.runInContext(toggleControlPanel[0], controlContext)
controlContext.toggleControlPanel()
assert.equal(controlContext.theme.controlVisible, true)
controlContext.toggleControlPanel()
assert.equal(controlContext.theme.controlVisible, false)
for (const [target, method] of [["systemMonitor-widget", "toggleSystemMonitor"], ["clock-widget", "toggleClockWidget"], ["powermenu", "togglePowerMenu"]])
    assert.ok(router.includes(`target: "${target}"\n        function toggle(): void { router.invoke("${method}") }`))
const popupContext = vm.createContext({
    theme: {
        cpuVisible: false, calendarVisible: false, controlVisible: false, powerMenuVisible: false,
        screenAvailable: false,
        activateFocusedPopupScreen() { return this.screenAvailable },
        openCalendar() { this.calendarVisible = true; this.calendarOpened = true }
    },
    variantHost: { settingsWindow: { close() { popupContext.settingsClosed = true } } },
    AppLauncherState: { hide() { popupContext.launcherHidden = true } }
})
vm.runInContext(variant.slice(variant.indexOf("    function toggleSystemMonitor()"), variant.indexOf("    Connections {")), popupContext)
for (const [method, property] of [["toggleSystemMonitor", "cpuVisible"], ["toggleClockWidget", "calendarVisible"], ["togglePowerMenu", "powerMenuVisible"]]) {
    popupContext[method]()
    assert.equal(popupContext.theme[property], false)
    popupContext.theme.screenAvailable = true
    popupContext[method]()
    assert.equal(popupContext.theme[property], true)
    if (method === "toggleClockWidget") assert.equal(popupContext.theme.calendarOpened, true)
    if (method === "togglePowerMenu") {
        assert.equal(popupContext.settingsClosed, true)
        assert.equal(popupContext.launcherHidden, true)
    }
    popupContext[method]()
    assert.equal(popupContext.theme[property], false)
    popupContext.theme.screenAvailable = false
}
popupContext.theme.screenAvailable = true
popupContext.theme.controlVisible = true
popupContext.togglePowerMenu()
assert.equal(popupContext.theme.controlVisible, true)
assert.equal(popupContext.theme.powerMenuVisible, true)
assert.match(variant, /PowerMenu \{ root: theme \}/)
assert.match(variant, /AppLauncherState\.launcherVisible && theme\.powerMenuVisible/)
assert.match(control, /visible: reveal > 0\.001/)
assert.match(control, /onRevealChanged: if \(!root\.controlVisible && reveal < 0\.01\)/)
assert.match(settings, /variantHost\.activeItem\.settingsTheme/)
assert.match(settings, /panel\.openPicker\("theme"\)/)
assert.match(settings, /panel\.openPicker\("wallpaper"\)/)
assert.doesNotMatch(settings, /Wallpaper path|Saved generated themes|Apply generated theme|Generate preview|selectedPreview/)
assert.match(settings, /onWallpaperSourcePathsChanged\(\)[\s\S]*?panel\.generateMissing\(\)/)
assert.match(updater, /\[ ! -e "\$root\/variants" \]/)
assert.match(updater, /QSR_CONFIG="\$DEST\/shell\.qml" "\$BARCTL" status/)

const settingsCalls = []
const settingsContext = vm.createContext({
    variantHost: { ready: false },
    theme: {
        closePopups: () => settingsCalls.push("closePopups"),
        barUnlocked: true,
        activateFocusedPopupScreen: () => true,
        currentThemeName: ""
    },
    visible: false,
    awaitingWallpaperSources: false,
    generateMissing: () => settingsCalls.push("generateMissing")
})
vm.runInContext(settings.slice(settings.indexOf("    function open()"), settings.indexOf("    function close()")), settingsContext)
settingsContext.open()
assert.equal(settingsContext.visible, false)
settingsContext.variantHost.ready = true
settingsContext.open()
assert.equal(settingsContext.visible, true)
assert.equal(settingsContext.theme.barUnlocked, false)
assert.equal(settingsContext.awaitingWallpaperSources, true)
assert.deepEqual(settingsCalls, ["closePopups", "generateMissing"])

const batchContext = vm.createContext({
    theme: { themeRoot: "/theme", wallpaperSourcePaths: ["/wallpapers", "/other wallpapers"] },
    themeGenerator: "/generator", generatedThemes: "/generated",
    batchProcess: { running: false }, batchPending: false, batchError: true, batchMessage: ""
})
vm.runInContext(settings.slice(settings.indexOf("    function generateMissing()"), settings.indexOf("    function open()")), batchContext)
batchContext.generateMissing()
assert.deepEqual(Array.from(batchContext.batchProcess.command), ["python3", "/generator", "generate-missing", "/theme", "/generated", "/wallpapers", "/other wallpapers", "--mode", "dark"])
assert.equal(batchContext.batchProcess.running, true)
assert.equal(batchContext.batchError, false)
batchContext.generateMissing()
assert.equal(batchContext.batchPending, true)

const calls = []
const activeItem = {
    applyTheme: payload => calls.push(["theme", payload]),
    applyLauncher: payload => calls.push(["launcher", payload]),
    reloadTheme: () => calls.push(["reload"]),
    systemUpdateRefresh: () => calls.push(["refresh"]),
    openPicker: mode => calls.push(["picker", mode])
}
const context = vm.createContext({
    variantHost: { ready: false, activeItem },
    pendingThemePayload: undefined,
    pendingLauncherPayload: undefined,
    pendingThemeReload: false,
    pendingPickerMode: "",
    pendingSystemRefresh: false
})
vm.runInContext(router.slice(router.indexOf("    function canDispatch()"), router.indexOf("    IpcHandler {")), context)
context.applyTheme("colors")
context.applyLauncher("launcher")
context.reloadTheme()
context.systemRefresh()
context.openPicker("wallpaper")
assert.equal(calls.length, 0)
context.variantHost.ready = true
context.flush()
assert.deepEqual(calls, [["theme", "colors"], ["launcher", "launcher"], ["reload"], ["refresh"], ["picker", "wallpaper"]])
context.flush()
assert.equal(calls.length, 5)
context.openPicker("theme")
assert.deepEqual(calls[5], ["picker", "theme"])

const switchResult = spawnSync(path.join(root, "bin/qs-barctl"), ["switch", "other"], { encoding: "utf8" })
assert.notEqual(switchResult.status, 0)
process.stdout.write("Single bar startup, controls, IPC queue, and updater checks passed\n")