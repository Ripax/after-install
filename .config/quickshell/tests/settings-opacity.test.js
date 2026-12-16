const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const cases = [
    { file: "Theme.qml", barOffset: 33, pillOffset: 34 }
]

for (const testCase of cases) {
    const source = fs.readFileSync(path.join(__dirname, "..", testCase.file), "utf8")
    const save = source.match(/function saveWidgets\(\) \{\s*(var line = [\s\S]*?)\n\s*widgetSaveProc\.command/)
    assert.ok(save, `${testCase.file}: saveWidgets exists`)

    const values = {
        modMemory: true, modBrightness: true, modClaude: false, modPower: false,
        modBluetooth: true, workspaceMode: "10", pickerStyle: "tanzaku",
        weatherImperial: false, clock12h: false, modNetwork: true,
        styleShadow: false, styleRadiusSmall: false, styleHeightMin: false,
        workspaceStyle: "default", barPosition: "top", styleBorder: true,
        modStatus: true, modQuick: true, modCpu: true, modVolume: true,
        modMpris: true, aiTool: "claude", styleFrost: false,
        launcherLogoMode: "text", launcherLogoText: "arch", launcherLogoIcon: "arch",
        archBadgePackages: true, archBadgeThemes: true, archBadgeShell: true,
        compactNetwork: false, compactBattery: false, compactBrightness: false,
        compactCpu: false, compactMemory: false, compactVolume: false,
        compactBluetooth: false, compactPower: false, compactMpris: false,
        barColor: "color01", modGpu: true, modCpuTemperature: true, modStorage: true,
        barSeps: [], iconOnlyGids: [], barTemperatureSource: "cpu",
        serializeWidgetColorStyles: () => "-", mprisBarStyle: "default",
        barShellStyle: "full", barBorderEnabled: true, panelTooltipBorderEnabled: true,
        barOpacity: 0.73, pillOpacity: 0.26,
        lockOutput: "DP-3", lockSecondaryMode: 0, lockBlur: 0.8,
        lockDim: 0.45, lockShowAvatar: true, lockClock12h: false,
        lockPhotoDirectory: "~/Pictures/wallpapers", lockPhotoInterval: 30,
        lockNewsUrl: "", lockGoldUrl: "", lockStockUrl: "", lockAuthLayout: [], lockWidgetLayout: [],
        lockNotificationMode: "privacy", lockPanelOpacity: 0, lockPanelBlur: 0, lockWidgetLayoutMode: "manual"
    }
    const line = vm.runInNewContext(`${save[1]}\nline`, values)
    const parts = line.split(" ")
    const wsField = 5
    assert.equal(parts[wsField + testCase.barOffset], "0.73")
    if (testCase.pillOffset) assert.equal(parts[wsField + testCase.pillOffset], "0.26")

    const offsets = [testCase.barOffset]
    if (testCase.pillOffset) offsets.push(testCase.pillOffset)
    for (const offset of offsets) {
        const property = offset === testCase.barOffset ? "barOpacity" : "pillOpacity"
        const restore = source.match(new RegExp(
            `if \\(parts\\.length > wsField \\+ ${offset} && isFinite\\(Number\\(parts\\[wsField \\+ ${offset}\\]\\)\\)\\)\\s*theme\\.${property} = [^\\n]+`
        ))
        assert.ok(restore, `${testCase.file}: ${property} restore exists`)
        function read(token, present = true) {
            const input = parts.slice(0, wsField + offset)
            if (present) input.push(token)
            const theme = { [property]: 0.5 }
            vm.runInNewContext(restore[0], { parts: input, wsField, theme })
            return theme[property]
        }
        assert.equal(read(parts[wsField + offset]), values[property])
        assert.equal(read("", false), 0.5)
        assert.equal(read("invalid"), 0.5)
        assert.equal(read("Infinity"), 0.5)
        assert.equal(read("-1"), 0)
        assert.equal(read("2"), 1)
    }
    process.stdout.write(`${testCase.file}: opacity settings passed\n`)
}