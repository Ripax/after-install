const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const vm = require("node:vm")
const { spawnSync } = require("node:child_process")

const root = path.join(__dirname, "..")
const script = path.join(root, "core/qs-system-update.sh")
const panel = fs.readFileSync(path.join(root, "panels/ArchUpdaterPanel.qml"), "utf8")
assert.match(panel, /panelUpdateRunner\.command = \[packageFrontendScript, "--launch", "bash", "-c", inner\]/)
assert.match(panel, /packageFrontendScript, "--aur-session"\]\.concat\(targets\)/)
assert.match(panel, /archPanel\.updateOneTheme\(modelData\.name\)/)
assert.doesNotMatch(panel, /function (?:reinstallTheme|removeTheme|reapplyCurrentTheme)\(/)
const gateFunction = panel.match(/function aurReviewTargets\(\) \{[\s\S]*?\n    \}/)
assert.ok(gateFunction)
const candidate = { name: "example-pkg", source: "aur", oldVer: "1", newVer: "2" }
const verdict = { repo: "aur", verdict: "WARN", old: "1", new: "2" }
const gateContext = {
    repoScanFresh: true, repoScanMatchesUpdates: true, repoGateComplete: true,
    root: { archGateDegraded: false, archGateState: "warn", archUpdates: [candidate] },
    gateMap: { "example-pkg": verdict }
}
const targets = context => Array.from(vm.runInNewContext(`(${gateFunction[0]})()`, context))
assert.deepEqual(targets(gateContext), ["example-pkg"])
for (const key of ["repoScanFresh", "repoScanMatchesUpdates", "repoGateComplete"]) {
    assert.deepEqual(targets({ ...gateContext, [key]: false }), [])
}
for (const state of ["idle", "scanning", "blocked", "degraded", "clean"]) {
    assert.deepEqual(targets({ ...gateContext, root: { ...gateContext.root, archGateState: state } }), [])
}
assert.deepEqual(targets({ ...gateContext, root: { ...gateContext.root, archGateDegraded: true } }), [])
for (const change of [{ verdict: "FAIL" }, { repo: "system" }, { old: "0" }, { new: "3" }]) {
    assert.deepEqual(targets({ ...gateContext, gateMap: { "example-pkg": { ...verdict, ...change } } }), [])
}
assert.deepEqual(targets({ ...gateContext, gateMap: {} }), [])
assert.deepEqual(targets({ ...gateContext, root: { ...gateContext.root, archUpdates: [{ ...candidate, name: "--noconfirm" }] } }), [])
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "qs-update-test-"))
try {
    const helper = path.join(temporary, "apply")
    const pacman = path.join(temporary, "pacman")
    fs.writeFileSync(helper, "#!/bin/bash\n# QS_ARCH_APPLY_PROTOCOL=2\n", { mode: 0o755 })
    fs.writeFileSync(pacman, "#!/bin/bash\nexit 0\n", { mode: 0o755 })
    const environment = { ...process.env, HOME: temporary, QS_ARCH_PACMAN_PROBE_COMMAND: pacman }
    const probe = spawnSync("bash", [script, "--probe", helper], { encoding: "utf8", env: environment })
    assert.equal(probe.status, 0)
    assert.equal(probe.stdout, `arch\tapply\t${helper}\t2\n`)
    const missing = spawnSync("bash", [script, "--probe", helper], {
        encoding: "utf8", env: { ...environment, QS_ARCH_PACMAN_PROBE_COMMAND: path.join(temporary, "missing") }
    })
    assert.equal(missing.stdout, "unsupported\tnone\t\t2\n")
    fs.writeFileSync(helper, "#!/bin/bash\n", { mode: 0o755 })
    const legacy = spawnSync("bash", [script, "--probe", helper], { encoding: "utf8", env: environment })
    assert.equal(legacy.stdout, `arch\tapply\t${helper}\tlegacy\n`)
    const terminal = path.join(temporary, "terminal")
    fs.writeFileSync(terminal, "#!/bin/bash\nprintf '<%s>\\n' \"$@\"\n", { mode: 0o755 })
    const launch = spawnSync("bash", [script, "--launch", "command with spaces", "arg'quoted"], {
        encoding: "utf8", env: { ...environment, QS_TEST_SYSTEM_UPDATE_ARGV_TERMINAL: terminal }
    })
    assert.equal(launch.status, 0)
    assert.equal(launch.stdout, "<command with spaces>\n<arg'quoted>\n")
    const bin = path.join(temporary, "bin")
    fs.mkdirSync(bin)
    const log = path.join(temporary, "helper-args")
    const yay = path.join(bin, "yay")
    fs.writeFileSync(yay, '#!/bin/bash\nprintf "%s\\n" "$@" > "$HELPER_LOG"\nexit "${HELPER_STATUS:-0}"\n', { mode: 0o755 })
    const aurEnv = { ...environment, PATH: bin, HELPER_LOG: log }
    const review = (args, input, env = aurEnv) => spawnSync("/bin/bash", [script, "--aur-review", ...args], {
        encoding: "utf8", env, input
    })
    assert.equal(review(["example-pkg", "other+pkg"], "\n").status, 0)
    assert.equal(fs.existsSync(log), false)
    assert.equal(review(["example-pkg", "other+pkg"], "INSTALL\n").status, 0)
    assert.equal(fs.readFileSync(log, "utf8"), "-S\n--aur\n--needed\n--confirm\n--\nexample-pkg\nother+pkg\n")
    fs.unlinkSync(log)
    const paru = path.join(bin, "paru")
    fs.writeFileSync(paru, '#!/bin/bash\nprintf "paru\\n" > "$HELPER_LOG"\nprintf "%s\\n" "$@" >> "$HELPER_LOG"\n', { mode: 0o755 })
    const terminalExec = path.join(temporary, "terminal-exec")
    fs.writeFileSync(terminalExec, '#!/bin/bash\nexec "$@"\n', { mode: 0o755 })
    const fullLaunch = spawnSync("/bin/bash", [script, "--launch", "/bin/bash", script, "--aur-session", "example-pkg"], {
        encoding: "utf8", input: "INSTALL\n", env: { ...aurEnv, QS_TEST_SYSTEM_UPDATE_ARGV_TERMINAL: terminalExec }
    })
    assert.equal(fullLaunch.status, 0)
    assert.match(fullLaunch.stdout, /Type INSTALL/)
    assert.equal(fs.readFileSync(log, "utf8"), "paru\n-S\n--aur\n--needed\n--confirm\n--\nexample-pkg\n")
    fs.unlinkSync(paru)
    fs.unlinkSync(log)
    for (const bad of ["--noconfirm", "pkg;touch /tmp/no", ""]) {
        assert.equal(review([bad], "INSTALL\n").status, 64)
        assert.equal(fs.existsSync(log), false)
    }
    assert.equal(review([], "INSTALL\n").status, 64)
    const failure = review(["example-pkg"], "INSTALL\n", { ...aurEnv, HELPER_STATUS: "7" })
    assert.equal(failure.status, 7)
    assert.match(failure.stderr, /AUR helper failed \(exit 7\)/)
    fs.unlinkSync(yay)
    const missingHelper = review(["example-pkg"], "INSTALL\n")
    assert.equal(missingHelper.status, 69)
    assert.match(missingHelper.stderr, /install paru or yay/)
    const missingTerminal = spawnSync("/bin/bash", [script, "--launch", "/bin/true"], {
        encoding: "utf8", env: aurEnv
    })
    assert.equal(missingTerminal.status, 69)
    assert.match(missingTerminal.stderr, /no supported terminal launcher/)
} finally {
    fs.rmSync(temporary, { recursive: true, force: true })
}
process.stdout.write("System updater probe and terminal checks passed\n")