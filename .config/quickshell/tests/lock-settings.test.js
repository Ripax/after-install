const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")
const os = require("node:os")
const { spawnSync } = require("node:child_process")

const base = path.join(__dirname, "..")
const themeSource = fs.readFileSync(path.join(base, "Theme.qml"), "utf8")
const panelSource = fs.readFileSync(path.join(base, "panels/SettingsPanel.qml"), "utf8")
const lockSource = fs.readFileSync(path.join(base, "lock_screen/LockScreen.qml"), "utf8")
const shellSource = fs.readFileSync(path.join(base, "shell.qml"), "utf8")
const opacityTest = fs.readFileSync(path.join(__dirname, "settings-opacity.test.js"), "utf8")

const fixture = opacityTest.match(/const values = (\{[\s\S]*?\n    \})/)
const save = themeSource.match(/function saveWidgets\(\) \{\s*(var line = [\s\S]*?)\n\s*widgetSaveProc\.command/)
assert.ok(fixture && save)
const values = vm.runInNewContext(`(${fixture[1]})`)
Object.assign(values, {
    lockOutput: "HDMI-A-1", lockSecondaryMode: 2, lockBlur: 0.33,
    lockDim: 0.67, lockShowAvatar: false, lockClock12h: true,
    lockPhotoDirectory: "~/Pictures/John's photos", lockPhotoInterval: 75,
    lockNewsUrl: "https://example.test/rss?a=1&b=two", lockGoldUrl: "https://example.test/gold",
    lockStockUrl: "https://example.test/stock",
    lockNotificationMode: "open", lockPanelOpacity: 0.63, lockPanelBlur: 0.42, lockWidgetLayoutMode: "grid",
    lockAuthLayout: [{ id: "password", visible: true }, { id: "clock", visible: false }, { id: "avatar", visible: false }],
    lockWidgetLayout: [{ id: "notification", visible: true, x: 0.25, y: 0.75, width: 0.3, height: 0.4 }, { id: "news", visible: true }, { id: "calendar", visible: true }, { id: "power", visible: false }, { id: "weather", visible: true }, { id: "player", visible: false }, { id: "gold", visible: false }, { id: "stock", visible: true }, { id: "usd", visible: true }]
})
const serialized = vm.runInNewContext(`${save[1]}\nline`, values)
const loaderStart = themeSource.indexOf("id: widgetLoadProc")
const bodyStart = themeSource.indexOf("var parts = this.text.trim().split", loaderStart)
const bodyEnd = themeSource.indexOf("theme._widgetsLoaded = true", bodyStart)
assert.ok(loaderStart >= 0 && bodyStart >= 0 && bodyEnd > bodyStart)
const load = themeSource.slice(bodyStart, bodyEnd + "theme._widgetsLoaded = true".length)
const defaults = { lockOutput: "DP-3", lockSecondaryMode: 0, lockBlur: 0.8,
    lockDim: 0.45, lockShowAvatar: true, lockClock12h: false }
const extras = { lockPhotoDirectory: "~/Pictures/wallpapers", lockPhotoInterval: 30,
    lockNewsUrl: "", lockGoldUrl: "", lockStockUrl: "", lockNotificationMode: "privacy",
    lockPanelOpacity: 0, lockPanelBlur: 0, lockWidgetLayoutMode: "manual" }
const layoutDefaults = { lockAuthLayout: [], lockWidgetLayout: [] }
function restore(input) {
    const theme = { ...defaults, ...extras, ...layoutDefaults, launcherLogoTextValid: () => true, launcherLogoIconValid: () => true }
    vm.runInNewContext(`(function () { ${load} }).call({ text: input })`, { theme, input })
    return theme
}
const restored = restore(serialized)
for (const name of Object.keys(defaults)) assert.equal(restored[name], values[name], name)
for (const name of Object.keys(extras)) assert.equal(restored[name], values[name], name)
for (const name of Object.keys(layoutDefaults)) assert.deepEqual(JSON.parse(JSON.stringify(restored[name])), values[name], name)
const temporaryDirectory = fs.mkdtempSync(path.join(os.tmpdir(), "qs-lock-settings-"))
try {
    const widgetSaveProc = {}
    const widgetsCachePath = path.join(temporaryDirectory, "widgets")
    const saveStart = themeSource.indexOf("function saveWidgets() {")
    const saveEnd = themeSource.indexOf("\n    }", saveStart)
    vm.runInNewContext(`${themeSource.slice(saveStart, saveEnd + 6)}\nsaveWidgets()`,
        { ...values, widgetSaveProc, widgetsCachePath })
    const result = spawnSync(widgetSaveProc.command[0], widgetSaveProc.command.slice(1),
        { input: widgetSaveProc.payload, encoding: "utf8" })
    assert.equal(result.status, 0, result.stderr)
    const saved = fs.readFileSync(widgetsCachePath, "utf8").trim()
    for (const name of Object.keys(extras)) assert.equal(restore(saved)[name], values[name], name)
    for (const name of Object.keys(layoutDefaults)) assert.deepEqual(JSON.parse(JSON.stringify(restore(saved)[name])), values[name], name)
    assert.equal(fs.statSync(widgetsCachePath).mode & 0o777, 0o600)
    assert.ok(!widgetSaveProc.command.join(" ").includes(values.lockPhotoDirectory))
    assert.ok(!widgetSaveProc.command.join(" ").includes(values.lockNewsUrl))
} finally {
    fs.rmSync(temporaryDirectory, { recursive: true, force: true })
}

const legacy = serialized.split(" ").slice(0, 40).join(" ")
for (const [name, value] of Object.entries(defaults)) assert.equal(restore(legacy)[name], value, name)
for (const [name, value] of Object.entries(extras)) assert.equal(restore(legacy)[name], value, name)
for (const [name, value] of Object.entries(layoutDefaults)) assert.deepEqual(restore(legacy)[name], value, name)
const extraOffset = 5 + 41
const oldExtras = serialized.split(" ")
const previousExtras = JSON.parse(decodeURIComponent(oldExtras[extraOffset]))
oldExtras[extraOffset] = encodeURIComponent(JSON.stringify(previousExtras.slice(0, 7)))
assert.equal(restore(oldExtras.join(" ")).lockNotificationMode, "privacy")
assert.equal(restore(oldExtras.join(" ")).lockPanelOpacity, 0)
assert.equal(restore(oldExtras.join(" ")).lockPanelBlur, 0)
oldExtras[extraOffset] = encodeURIComponent(JSON.stringify([...previousExtras.slice(0, 8), 0.9, 0.9]))
assert.equal(restore(oldExtras.join(" ")).lockPanelOpacity, 0.9)
assert.equal(restore(oldExtras.join(" ")).lockPanelBlur, 0.9)
oldExtras[extraOffset] = encodeURIComponent(JSON.stringify(previousExtras.slice(0, 10)))
assert.equal(restore(oldExtras.join(" ")).lockWidgetLayoutMode, "manual")
assert.deepEqual(JSON.parse(JSON.stringify(restore(oldExtras.join(" ")).lockWidgetLayout)), values.lockWidgetLayout)
oldExtras[extraOffset] = encodeURIComponent(JSON.stringify([...previousExtras.slice(0, 10), "invalid"]))
assert.equal(restore(oldExtras.join(" ")).lockWidgetLayoutMode, "manual")
const invalidExtras = serialized.split(" ")
invalidExtras[extraOffset] = "%not-valid"
for (const [name, value] of Object.entries(extras)) assert.equal(restore(invalidExtras.join(" "))[name], value, name)
invalidExtras[extraOffset] = encodeURIComponent(JSON.stringify(["", 999999, "", "", "", [], [], "invalid"]))
assert.equal(restore(invalidExtras.join(" ")).lockNotificationMode, "privacy")
assert.equal(restore(invalidExtras.join(" ")).lockPhotoInterval, 86400)
invalidExtras[extraOffset] = encodeURIComponent(JSON.stringify(["", 30, "", "", "", [], [], true]))
assert.equal(restore(invalidExtras.join(" ")).lockNotificationMode, "privacy")
invalidExtras[extraOffset] = encodeURIComponent(JSON.stringify(["", 1, "", "", ""]))
assert.equal(restore(invalidExtras.join(" ")).lockPhotoInterval, 5)
invalidExtras[extraOffset] = encodeURIComponent(JSON.stringify(["", 30, "", "", "", [], [], "privacy", -4, 3]))
assert.equal(restore(invalidExtras.join(" ")).lockPanelOpacity, 0)
assert.equal(restore(invalidExtras.join(" ")).lockPanelBlur, 1)
const invalid = restore(legacy + " invalid/name 9 Infinity nope 2 bad")
for (const [name, value] of Object.entries(defaults)) assert.equal(invalid[name], value, name)
const clamped = restore(legacy + " - 1 -3 2 0 1")
assert.equal(clamped.lockOutput, "")
assert.equal(clamped.lockSecondaryMode, 1)
assert.equal(clamped.lockBlur, 0)
assert.equal(clamped.lockDim, 1)
assert.equal(clamped.lockShowAvatar, false)
assert.equal(clamped.lockClock12h, true)
values.lockOutput = ""
const automatic = vm.runInNewContext(`${save[1]}\nline`, values)
assert.equal(restore(automatic).lockOutput, "")
values.lockOutput = "bad'output"
assert.equal(restore(vm.runInNewContext(`${save[1]}\nline`, values)).lockOutput, "")

const outputFunction = panelSource.match(/function lockOutputOptions\(\) \{[\s\S]*?\n    \}/)
assert.ok(outputFunction)
const context = { theme: { lockOutput: "DP-3" }, Quickshell: { screens: [
    { name: "HDMI-A-1", width: 1920, height: 1080 },
    { name: "", width: 0, height: 0 }
] } }
vm.createContext(context)
vm.runInContext(outputFunction[0], context)
let options = JSON.parse(JSON.stringify(context.lockOutputOptions()))
assert.deepEqual(options, [{ label: "Automatic", value: "" },
    { label: "HDMI-A-1", value: "HDMI-A-1" }, { label: "DP-3 (disconnected)", value: "DP-3" }])
context.Quickshell.screens.push({ name: "DP-3", width: 100, height: 100 })
options = JSON.parse(JSON.stringify(context.lockOutputOptions()))
assert.equal(options.filter(option => option.value === "DP-3").length, 1)
assert.equal(options[2].label, "DP-3")

for (const name of Object.keys(defaults)) {
    assert.match(panelSource, new RegExp(`setting: "${name}"`))
    assert.match(lockSource, new RegExp(`lockSettings\\.${name}`))
    assert.match(themeSource, new RegExp(`on${name[0].toUpperCase() + name.slice(1)}Changed:.*saveWidgets`))
}
for (const name of Object.keys(extras)) {
    const settingSource = name === "lockWidgetLayoutMode" ? fs.readFileSync(path.join(base, "panels/LockLayoutEditor.qml"), "utf8") : panelSource
    assert.match(settingSource, name === "lockPhotoInterval" ? /lockPhotoInterval = value/ : name === "lockWidgetLayoutMode" ? /lockWidgetLayoutMode =/ : new RegExp(`setting: "${name}"`))
    assert.match(lockSource, new RegExp(`lockSettings\\.${name}`))
    assert.match(themeSource, new RegExp(`on${name[0].toUpperCase() + name.slice(1)}Changed:.*saveWidgets`))
}
assert.match(themeSource, /write\(payload\); stdinEnabled = false/)
assert.doesNotMatch(lockSource, /onModeRequested/)
assert.match(lockSource, /surface\.isAuthenticationScreen \|\| root\.secondaryMode === 1\) && wallpaper\.status === Image\.Ready/)
assert.match(lockSource, /surface\.screen && root\.wallpapers\[surface\.screen\.name\]/)
assert.match(lockSource, /source: root\.fileUrl\(useFallback \? root\.fallbackWallpaper : imagePath\)/)
assert.match(shellSource, /lockSettings: bar\.settingsTheme/)
process.stdout.write("Lock screen preferences, cache compatibility, and bindings passed\n")