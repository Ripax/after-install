const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const cases = [
    { file: "modules/NetworkWidget.qml", color: "root.seal" },
    { file: "variants/V2/modules/NetworkWidget.qml", color: "rootMod.contentColor" }
]

for (const testCase of cases) {
    const source = fs.readFileSync(path.join(__dirname, "..", testCase.file), "utf8")
    const icon = source.match(/IconText\s*\{\s*anchors\.verticalCenter: parent\.verticalCenter\s*visible: ([^\n]+)\s*text: "\\uE32A"\s*color: ([^\n]+)/)
    assert.ok(icon, `${testCase.file}: VPN icon exists`)
    assert.equal(icon[2].trim(), testCase.color, `${testCase.file}: VPN icon uses the themed color`)

    const root = { seal: "accent", vpnStatus: { connected: false, checking: false, reachable: false } }
    const rootMod = { contentColor: "widget-contrast" }
    const context = { root, rootMod }
    for (const connected of [false, true]) {
        for (const checking of [false, true]) {
            for (const reachable of [false, true]) {
                Object.assign(root.vpnStatus, { connected, checking, reachable })
                assert.equal(vm.runInNewContext(icon[1], context), connected)
                assert.equal(vm.runInNewContext(icon[2], context), testCase.color === "root.seal" ? root.seal : rootMod.contentColor)
            }
        }
    }
    root.seal = "new-accent"
    rootMod.contentColor = "new-widget-contrast"
    assert.equal(vm.runInNewContext(icon[2], context), testCase.color === "root.seal" ? root.seal : rootMod.contentColor)
    assert.match(source, /root\.vpnStatus\.statusText/)
    process.stdout.write(`${testCase.file}: VPN icon theme binding passed\n`)
}