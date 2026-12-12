const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { spawnSync } = require("node:child_process")

const temporary = fs.mkdtempSync(path.join(os.tmpdir(), "qs-media-"))
try {
    const pictures = path.join(temporary, "Custom Pictures")
    const videos = path.join(temporary, "Custom Videos")
    fs.mkdirSync(pictures)
    fs.mkdirSync(videos)
    fs.writeFileSync(path.join(pictures, "screenshot-test.png"), "image")
    fs.writeFileSync(path.join(videos, "recording-test.mp4"), "video")
    for (const file of ["MediaBrowserPanel.qml", "MediaBrowserCarousel.qml", "MediaBrowserHearthstone.qml"]) {
        const source = fs.readFileSync(path.join(__dirname, "..", "panels", file), "utf8")
        const body = source.match(/function buildScanCmd\(\) \{([\s\S]*?)\n    \}/)
        assert.ok(body, `${file}: scan command exists`)
        for (const isVideos of [false, true]) {
            const command = new Function("isVideos", body[1])(isVideos)
            const result = spawnSync(command[0], command.slice(1), {
                encoding: "utf8",
                env: { ...process.env, HOME: temporary, XDG_PICTURES_DIR: pictures, XDG_VIDEOS_DIR: videos }
            })
            assert.equal(result.status, 0, `${file}: scan succeeded`)
            assert.ok(result.stdout.includes(isVideos ? path.join(videos, "recording-test.mp4") : path.join(pictures, "screenshot-test.png")), `${file}: scans configured XDG directory`)
        }
    }
} finally {
    fs.rmSync(temporary, { recursive: true, force: true })
}
process.stdout.write("Media browser XDG directory checks passed\n")