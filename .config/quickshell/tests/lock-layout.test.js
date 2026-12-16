const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const layout = {}
vm.createContext(layout)
vm.runInContext(fs.readFileSync(path.join(__dirname, "../lock_screen/LockLayout.js"), "utf8"), layout)
const plain = value => JSON.parse(JSON.stringify(value))

assert.deepEqual(plain(layout.defaults("auth", false)), [
    { id: "clock", visible: true }, { id: "password", visible: true }
])
const normalized = layout.normalize("auth", [
    { id: "password", visible: false }, { id: "clock", visible: false },
    { id: "clock", visible: true }, { id: "unknown", visible: true }
], false)
assert.deepEqual(plain(normalized), [
    { id: "password", visible: true }, { id: "clock", visible: false }
])
assert.deepEqual(plain(layout.move(normalized, 0, 1)).map(item => item.id), ["clock", "password"])
assert.equal(layout.setVisible(normalized, "password", false)[0].visible, true)
const widgets = layout.setVisible(layout.move(layout.defaults("widgets"), 3, 0), "gold", false)
assert.deepEqual(plain(layout.normalize("widgets", JSON.parse(JSON.stringify(widgets)))), plain(widgets))
for (const id of ["power", "weather", "player", "notification"])
    assert.equal(widgets.find(item => item.id === id).visible, id === "weather" || id === "notification")
const positioned = layout.setPosition(widgets, "weather", 1.5, 0.25)
const restored = layout.normalize("widgets", JSON.parse(JSON.stringify(positioned)))
assert.deepEqual(plain(restored.find(item => item.id === "weather")), { id: "weather", visible: true, x: 1, y: 0.25 })
assert.deepEqual(plain(layout.setVisible(restored, "weather", false).find(item => item.id === "weather")),
    { id: "weather", visible: false, x: 1, y: 0.25 })
const sized = layout.setSize(restored, "weather", 0.3, 0.4)
const moved = layout.setPosition(sized, "weather", 0.2, 0.7)
assert.deepEqual(plain(layout.normalize("widgets", JSON.parse(JSON.stringify(layout.setVisible(moved, "weather", false)))).find(item => item.id === "weather")),
    { id: "weather", visible: false, x: 0.2, y: 0.7, width: 0.3, height: 0.4 })
const all = layout.defaults("widgets").map(item => ({ ...item, visible: true }))
for (const [width, height] of [[1920, 1080], [800, 600], [200, 150], [40, 20], [0, 0]]) {
    for (const hideNotification of [true, false]) {
        const grid = layout.grid(all, width, height, hideNotification)
        const panels = Object.values(grid)
        assert.equal(panels.length, all.length - Number(hideNotification))
        for (const panel of panels) {
            assert.ok(panel.x >= 0 && panel.y >= 0 && panel.width >= 0 && panel.height >= 0)
            assert.ok(panel.x + panel.width <= width + 1e-8)
        }
        for (let first = 0; first < panels.length; first++) for (let second = first + 1; second < panels.length; second++) {
            const a = panels[first], b = panels[second]
            assert.ok(a.x + a.width <= b.x + 1e-8 || b.x + b.width <= a.x + 1e-8 ||
                a.y + a.height <= b.y + 1e-8 || b.y + b.height <= a.y + 1e-8)
        }
    }
}
const restricted = layout.grid([{ id: "news", visible: true, width: 0.1, height: 0.2 }], 1000, 500, false).news
assert.equal(restricted.width, 100)
assert.equal(restricted.height, 100)
process.stdout.write("Lock layout normalization, reordering and visibility passed\n")