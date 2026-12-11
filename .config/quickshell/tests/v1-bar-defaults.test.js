const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const base = path.join(__dirname, "..")
const bar = fs.readFileSync(path.join(base, "BarSlot.qml"), "utf8")
const themeSource = fs.readFileSync(path.join(base, "Theme.qml"), "utf8")
const expectedOrder = "G1,G2,G15,G4,G5,G14,G7|G8|G9,G10,G6,G11,G12,G13,G3"
const expectedSplits = "011111|110011|11"

function method(source, name, indent = 4) {
    const expression = new RegExp(`^ {${indent}}function ${name}\\([^\\n]*\\) \\{[\\s\\S]*?^ {${indent}}\\}`, "m")
    const match = source.match(expression)
    assert.ok(match, `${name} exists`)
    return match[0]
}

function property(source, name) {
    const match = source.match(new RegExp(`^\\s*property\\s+(?:bool|string|real|int|var)\\s+${name}:\\s*([^\\n/]+)`, "m"))
    assert.ok(match, `${name} exists`)
    return vm.runInNewContext(match[1].trim())
}

function model(name) {
    const match = bar.match(new RegExp(`ListModel \\{\\s*id: ${name}([\\s\\S]*?)\\n\\s*\\}`))
    assert.ok(match, `${name} exists`)
    const values = [...match[1].matchAll(/gid: "(G\d+)"/g)].map(entry => entry[1])
    return {
        values,
        count: values.length,
        get(index) { return { gid: this.values[index] } },
        setProperty(index, key, value) { assert.equal(key, "gid"); this.values[index] = value }
    }
}

const leftModel = model("leftModel")
const centerMatch = bar.match(/ListModel \{ id: centerModel; ListElement \{ gid: "(G\d+)" \} \}/)
assert.ok(centerMatch, "centerModel exists")
const centerModel = { values: [centerMatch[1]], count: 1, get(index) { return { gid: this.values[index] } }, setProperty(index, key, value) { this.values[index] = value } }
const rightModel = model("rightModel")
const registry = Object.fromEntries(Array.from({ length: 15 }, (_, index) => [`G${index + 1}`, true]))
let orderSaves = 0
const layout = { leftModel, centerModel, rightModel, registry, _orderLoaded: true, saveOrder() { orderSaves++ } }
vm.createContext(layout)
for (const name of ["applyTo", "applyOrder", "resetOrder"]) vm.runInContext(method(bar, name), layout)
const order = () => [leftModel, centerModel, rightModel].map(region => region.values.join(",")).join("|")
assert.equal(order(), expectedOrder)
const customOrder = "G3,G2,G15,G4,G5,G14,G7|G8|G9,G10,G6,G11,G12,G13,G1"
layout.applyOrder(customOrder)
assert.equal(order(), customOrder)
layout.applyOrder("G1,G1,G1,G1,G1,G1,G1|G8|G9,G10,G6,G11,G12,G13,G3")
assert.equal(order(), customOrder)
layout.resetOrder()
assert.equal(order(), expectedOrder)
assert.equal(orderSaves, 1)

const island = {
    leftSplits: property(bar, "leftSplits"),
    rightSplits: property(bar, "rightSplits"),
    boundarySplits: property(bar, "boundarySplits")
}
vm.createContext(island)
for (const name of ["_b2s", "_s2b", "serializeSplits"]) {
    const match = bar.match(new RegExp(`function ${name}\\([^\\n]*`))
    assert.ok(match, `${name} exists`)
    vm.runInContext(match[0], island)
}
vm.runInContext(method(bar, "applySplits", 8), island)
assert.equal(island.serializeSplits(), expectedSplits)
island.applySplits("000000|111111|00")
assert.equal(island.serializeSplits(), "000000|111111|00")
const reset = bar.match(/defaultLayout: function \(\) \{([\s\S]*?)\n\s*\}/)
assert.ok(reset)
layout.root = { barAnim: 4 }
vm.runInNewContext(reset[1], { island, barSlot: layout })
assert.equal(island.serializeSplits(), expectedSplits)
assert.equal(order(), expectedOrder)
assert.equal(layout.root.barAnim, 0)

const expectedPreferences = {
    barColor: "color03", barOpacity: 0.97, pillOpacity: 0.14,
    styleBorder: true, styleShadow: false, styleRadiusSmall: false, styleFrost: true,
    modMemory: false, modBrightness: true, modClaude: false, modPower: false,
    modBluetooth: false, modNetwork: true, modStatus: true, modQuick: false,
    modCpu: false, modVolume: true, modMpris: true,
    workspaceMode: "5", workspaceStyle: "magic", barPosition: "top",
    launcherLogoMode: "icon", launcherLogoText: "hyprland", launcherLogoIcon: "hyprland",
    weatherImperial: false, clock12h: true, aiTool: "claude",
    archBadgePackages: true, archBadgeThemes: true, archBadgeShell: true,
    compactNetwork: true, compactBattery: false, compactBrightness: false,
    compactCpu: false, compactMemory: false, compactVolume: false,
    compactBluetooth: false, compactPower: false, compactMpris: false,
    barAnim: 0
}
for (const [name, value] of Object.entries(expectedPreferences))
    assert.equal(property(themeSource, name), value, `${name} default`)

let widgetSaves = 0
const compact = { ...expectedPreferences, _widgetsLoaded: true, saveWidgets() { widgetSaves++ } }
compact.compactNetwork = false
compact.compactCpu = true
compact.modCpu = true
vm.createContext(compact)
vm.runInContext(method(themeSource, "resetCompactDisplayModes"), compact)
compact.resetCompactDisplayModes()
assert.equal(compact.compactNetwork, true)
assert.equal(compact.compactCpu, false)
assert.equal(compact.modCpu, true)
assert.equal(widgetSaves, 1)
compact.resetCompactDisplayModes()
assert.equal(widgetSaves, 1)

const loaderStart = themeSource.indexOf("id: widgetLoadProc")
const bodyStart = themeSource.indexOf("var parts = this.text.trim().split", loaderStart)
const bodyEnd = themeSource.indexOf("theme._widgetsLoaded = true", bodyStart)
assert.ok(loaderStart >= 0 && bodyStart >= 0 && bodyEnd > bodyStart)
const load = themeSource.slice(bodyStart, bodyEnd + "theme._widgetsLoaded = true".length)
const fresh = { ...expectedPreferences }
vm.runInNewContext(`(function () { ${load} }).call({ text: "" })`, { theme: fresh })
for (const [name, value] of Object.entries(expectedPreferences))
    assert.equal(fresh[name], value, `${name} survives empty cache`)
assert.equal(fresh._widgetsLoaded, true)
const restored = {
    ...expectedPreferences,
    launcherLogoTextValid: value => ["omarchy", "hyprland", "arch", "omacom"].includes(value),
    launcherLogoIconValid: value => ["omarchy", "hyprland", "arch"].includes(value)
}
const custom = "1 0 1 1 1 10 carousel 1 0 0 1 1 0 numbers bottom 0 0 1 1 0 0 codex 0 text arch arch 0 0 0 1 1 1 1 1 1 1 0 1 0.40 0.30"
vm.runInNewContext(`(function () { ${load} }).call({ text: input })`, { theme: restored, input: custom })
assert.equal(restored.modMemory, true)
assert.equal(restored.workspaceMode, "10")
assert.equal(restored.workspaceStyle, "numbers")
assert.equal(restored.barPosition, "bottom")
assert.equal(restored.compactNetwork, false)
assert.equal(restored.compactBattery, true)
assert.equal(restored.barOpacity, 0.4)
assert.equal(restored.pillOpacity, 0.3)
assert.equal(restored._widgetsLoaded, true)

process.stdout.write("V1 bar defaults, cache overrides, and layout reset passed\n")