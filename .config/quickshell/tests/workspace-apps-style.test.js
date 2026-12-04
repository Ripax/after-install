const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const files = ["modules/WorkspaceWidget.qml", "variants/V2/modules/WorkspaceWidget.qml"]

for (const file of files) {
    const source = fs.readFileSync(path.join(__dirname, "..", file), "utf8")
    const defaultStyle = source.match(/readonly property bool useDefaultStyle: ([\s\S]*?)\n\s*implicitWidth:/)[1]
    const width = source.match(/implicitWidth: (root\.workspaceStyle === "numbers"[\s\S]*?)\n\s*implicitHeight:/)[1]
    const glow = source.slice(source.indexOf("// glow "), source.indexOf("// pill /"))
    const dot = source.slice(source.indexOf("// pill /"), source.indexOf("// ── NUMBERS"))
    const image = source.match(/id: appImage\s+visible: ([^\n]+)/)[1]
    const fallback = source.match(/visible: (root\.workspaceStyle === "magic" && appWindow && appImage\.status !== Image\.Ready)/)[1]

    assert.match(glow, /visible: wsCell\.useDefaultStyle/)
    assert.match(dot, /visible: wsCell\.useDefaultStyle/)

    function render(style, focused, hasWindow, ready) {
        const context = {
            root: { workspaceStyle: style },
            isFocused: focused,
            appWindow: hasWindow ? {} : null,
            Image: { Ready: 1 },
            status: ready ? 1 : 0,
            appImage: { status: ready ? 1 : 0 }
        }
        return {
            defaultStyle: Boolean(vm.runInNewContext(defaultStyle, context)),
            width: vm.runInNewContext(width, context),
            image: Boolean(vm.runInNewContext(image, context)),
            fallback: Boolean(vm.runInNewContext(fallback, context))
        }
    }

    for (const focused of [false, true]) {
        const empty = render("magic", focused, false, false)
        const defaultEmpty = render("default", focused, false, false)
        assert.deepEqual(empty, defaultEmpty, `${file}: empty Apps workspace matches default`)
        assert.equal(empty.defaultStyle, true)
        assert.equal(empty.width, focused ? 32 : 16)
        assert.deepEqual(render("magic", focused, true, true), {
            defaultStyle: false, width: focused ? 20 : 18, image: true, fallback: false
        })
        assert.deepEqual(render("magic", focused, true, false), {
            defaultStyle: false, width: focused ? 20 : 18, image: false, fallback: true
        })
        assert.equal(render("numbers", focused, false, false).defaultStyle, false)
    }
    process.stdout.write(`${file}: Apps workspace indicators passed\n`)
}