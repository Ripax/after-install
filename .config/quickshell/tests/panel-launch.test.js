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

const theme = fs.readFileSync(path.join(root, "Theme.qml"), "utf8")
const networkPanel = fs.readFileSync(path.join(root, "panels", "NetworkPanel.qml"), "utf8")
const networkWidget = fs.readFileSync(path.join(root, "modules", "NetworkWidget.qml"), "utf8")
assert.match(theme, /qs-panel-launch\.sh/)
assert.match(theme, /launcher\.replace\(\/'\/g, "'\\\\''"\) \+ "' network"/)
assert.match(networkPanel, /id: wifiRunner; command: \["bash", "-c", root\.launchWifiCmd\]/)
assert.match(networkPanel, /if \(!wifiRunner\.running\) wifiRunner\.running = true/)
assert.match(networkWidget, /id: clickRunner; command: \["bash", "-c", root\.launchWifiCmd\]/)
assert.match(networkWidget, /if \(!clickRunner\.running\) clickRunner\.running = true/)

function program(name, body = "exit 0") {
    fs.writeFileSync(path.join(bin, name), `#!/bin/bash\nprintf '%s' '${name}' >> "$CALLS"\nfor arg in "$@"; do printf ' <%s>' "$arg" >> "$CALLS"; done\nprintf '\\n' >> "$CALLS"\n${body}\n`, { mode: 0o755 })
}
function run(action, extraEnv = {}) {
    fs.writeFileSync(log, "")
    const result = spawnSync("/bin/bash", [path.join(root, "core/qs-panel-launch.sh"), action], {
        encoding: "utf8", env: { PATH: bin, HOME: temporary, CALLS: log, ...extraEnv }
    })
    return { ...result, calls: fs.readFileSync(log, "utf8") }
}

try {
    const wifiCommandBody = theme.match(/readonly property string launchWifiCmd: \{([\s\S]*?)\n    \}/)[1]
    const wifiCommand = new Function("Qt", wifiCommandBody)({
        resolvedUrl: () => "file:///tmp/Network%20user%27s/core/qs-panel-launch.sh"
    })
    program("bash")
    fs.writeFileSync(log, "")
    let commandResult = spawnSync("/bin/bash", ["-c", wifiCommand], {
        encoding: "utf8", env: { PATH: bin, HOME: temporary, CALLS: log }
    })
    assert.equal(commandResult.status, 0)
    assert.equal(fs.readFileSync(log, "utf8"), "bash </tmp/Network user's/core/qs-panel-launch.sh> <network>\n")

    program("btop")
    program("kitty")
    program("tzselect")
    program("timedatectl")
    let timezone = run("timezone")
    assert.equal(timezone.status, 0)
    assert.match(timezone.calls, /^kitty <bash> <-c> <zone=\$\(tzselect\)/)
    program("kitty", 'exec /bin/bash "${@:2}"')
    program("tzselect", "printf 'Europe/London\\n'")
    timezone = run("timezone")
    assert.equal(timezone.status, 0)
    assert.match(timezone.calls, /timedatectl <set-timezone> <Europe\/London>/)
    program("tzselect", "exit 1")
    timezone = run("timezone")
    assert.notEqual(timezone.status, 0)
    assert.doesNotMatch(timezone.calls, /^timedatectl /m)
    program("kitty")
    let result = run("btop")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "kitty <btop>\n")

    program("bluetui")
    result = run("bluetooth")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "kitty <bluetui>\n")
    program("blueman-manager")
    result = run("bluetooth")
    assert.equal(result.calls, "blueman-manager\n")
    fs.unlinkSync(path.join(bin, "blueman-manager"))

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

    program("systemctl")
    program("nmtui")
    program("hyprctl", "printf 'ok\\n'")
    result = run("network", { HYPRLAND_INSTANCE_SIGNATURE: "test-instance" })
    assert.equal(result.status, 0)
    assert.match(result.calls, /^hyprctl <dispatch> <hl\.dsp\.exec_cmd\("exec \/bin\/bash '.*qs-panel-launch\.sh' network-inner", \{ float = true \}\)>\n$/)

    const unusualDir = path.join(temporary, `space 'quote" back\\slash`)
    fs.mkdirSync(unusualDir)
    const unusualLauncher = path.join(unusualDir, "launcher.sh")
    fs.copyFileSync(path.join(root, "core/qs-panel-launch.sh"), unusualLauncher)
    fs.writeFileSync(log, "")
    const unusualResult = spawnSync("/bin/bash", [unusualLauncher, "network"], {
        encoding: "utf8", env: { PATH: bin, HOME: temporary, CALLS: log, HYPRLAND_INSTANCE_SIGNATURE: "test-instance" }
    })
    assert.equal(unusualResult.status, 0)
    const shellPath = unusualLauncher.replace(/'/g, "'\\''")
    const luaCommand = `exec /bin/bash '${shellPath}' network-inner`.replace(/\\/g, "\\\\").replace(/"/g, '\\"')
    assert.equal(fs.readFileSync(log, "utf8"), `hyprctl <dispatch> <hl.dsp.exec_cmd("${luaCommand}", { float = true })>\n`)

    program("hyprctl", "printf 'error\\n'")
    result = run("network", { HYPRLAND_INSTANCE_SIGNATURE: "test-instance" })
    assert.equal(result.status, 0)
    assert.match(result.calls, /systemctl <is-active> <--quiet> <NetworkManager>\nkitty <--class> <qs-network-settings> <nmtui>\n$/)

    result = run("network-inner", { HYPRLAND_INSTANCE_SIGNATURE: "test-instance" })
    assert.equal(result.status, 0)
    assert.doesNotMatch(result.calls, /hyprctl/)

    result = run("network")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "systemctl <is-active> <--quiet> <NetworkManager>\nkitty <--class> <qs-network-settings> <nmtui>\n")

    program("kitty", '[[ "$1" != "--class" ]]')
    result = run("network")
    assert.equal(result.status, 0)
    assert.match(result.calls, /kitty <nmtui>\n$/)

    program("foot")
    result = run("network")
    assert.equal(result.status, 0)
    assert.match(result.calls, /foot <nmtui>\n$/)
    fs.unlinkSync(path.join(bin, "foot"))

    program("nm-connection-editor")
    result = run("network")
    assert.equal(result.status, 0)
    assert.match(result.calls, /nm-connection-editor\n$/)

    program("systemctl", "exit 1")
    program("impala")
    program("kitty")
    result = run("network")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "systemctl <is-active> <--quiet> <NetworkManager>\nkitty <--class> <qs-network-settings> <impala>\n")

    program("kitty")
    result = run("btop")
    assert.equal(result.status, 0)
    assert.equal(result.calls, "kitty <btop>\n")

    program("notify-send")
    result = run("btop")
    assert.equal(result.status, 0)
    assert.match(result.calls, /kitty <btop>\n$/)

    program("kitty", "exit 1")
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

    program("systemctl")
    program("nm-connection-editor", "exit 1")
    result = run("network")
    assert.notEqual(result.status, 0)
    assert.match(result.stderr, /Open network settings failed; NetworkManager settings could not start/)
    assert.match(result.calls, /notify-send <-a> <QS-Shell> <Open network settings failed>/)

    fs.unlinkSync(path.join(bin, "nmtui"))
    fs.unlinkSync(path.join(bin, "nm-connection-editor"))
    result = run("network")
    assert.notEqual(result.status, 0)
    assert.doesNotMatch(result.calls, /kitty/)
    assert.match(result.stderr, /Install nmtui/)

    program("systemctl", "exit 1")
    result = run("network")
    assert.notEqual(result.status, 0)
    assert.match(result.stderr, /iwd settings could not start/)

    result = run("invalid")
    assert.equal(result.status, 64)
} finally {
    fs.rmSync(temporary, { recursive: true, force: true })
}

process.stdout.write("Panel launcher fallback checks passed\n")