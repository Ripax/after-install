const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { spawnSync } = require("node:child_process")

const root = path.join(__dirname, "..")
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "qs-panel-launch-"))
const bin = path.join(temporary, "bin")
const log = path.join(temporary, "calls")
fs.mkdirSync(bin)

for (const [file, action] of [["VolumePanel.qml", "audio"], ["CpuPanel.qml", "btop"], ["MemoryPanel.qml", "btop"], ["BatteryPanel.qml", "btop"]]) {
    const source = fs.readFileSync(path.join(root, "panels", file), "utf8")
    assert.match(source, new RegExp(`qs-panel-launch\\.sh.*"${action}"`))
    assert.match(source, /if \(!(?:audio|btop)Runner\.running\) (?:audio|btop)Runner\.running = true/)
}

function program(name, body = "exit 0") {
    fs.writeFileSync(path.join(bin, name), `#!/bin/bash\nprintf '%s' '${name}' >> "$CALLS"\nfor arg in "$@"; do printf ' <%s>' "$arg" >> "$CALLS"; done\nprintf '\\n' >> "$CALLS"\n${body}\n`, { mode: 0o755 })
}
function run(action) {
    fs.writeFileSync(log, "")
    const result = spawnSync("/bin/bash", [path.join(root, "core/qs-panel-launch.sh"), action], {
        encoding: "utf8", env: { PATH: bin, HOME: temporary, CALLS: log }
    })
    return { ...result, calls: fs.readFileSync(log, "utf8") }
}

try {
    program("btop")
    program("kitty")
    let result = run("btop")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "kitty <btop>\n")

    program("alsamixer")
    program("amixer")
    result = run("audio")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "amixer <-D> <pulse> <scontrols>\nkitty <alsamixer> <-D> <pulse>\n")

    program("amixer", "exit 1")
    result = run("audio")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "amixer <-D> <pulse> <scontrols>\nkitty <alsamixer>\n")

    program("pavucontrol")
    result = run("audio")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "pavucontrol\n")

    program("omarchy-launch-audio", "exit 1")
    result = run("audio")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "omarchy-launch-audio\npavucontrol\n")

    program("omarchy-launch-floating-terminal-with-presentation")
    result = run("btop")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "omarchy-launch-floating-terminal-with-presentation <btop>\n")

    program("notify-send")
    program("omarchy-launch-floating-terminal-with-presentation", "exit 1")
    result = run("btop")
    assert.notEqual(result.status, 0)
    assert.match(result.calls, /notify-send <-a> <QS-Shell> <Open btop failed>/)

    fs.unlinkSync(path.join(bin, "btop"))
    result = run("btop")
    assert.notEqual(result.status, 0)
    assert.match(result.stderr, /Open btop failed/)
    assert.match(result.calls, /notify-send <-a> <QS-Shell> <Open btop failed>/)

    fs.unlinkSync(path.join(bin, "alsamixer"))
    program("pavucontrol", "exit 1")
    result = run("audio")
    assert.notEqual(result.status, 0)
    assert.match(result.calls, /notify-send <-a> <QS-Shell> <Open audio failed>/)

    result = run("invalid")
    assert.equal(result.status, 64)
} finally {
    fs.rmSync(temporary, { recursive: true, force: true })
}

process.stdout.write("Panel launcher fallback checks passed\n")