import QtQuick
import QtTest
import "../lock_screen" as Lock
import "../lock_screen/ScreenSelection.js" as ScreenSelection
import "../services" as Services

TestCase {
    id: testCase
    name: "LockDashboard"
    when: windowShown
    visible: true
    width: 800
    height: 600

    Services.LockDashboardState { id: dashboardData }
    Services.LockPhotoState { id: slideshow; rotationInterval: 30 }
    Lock.SecondaryScreen {
        id: screen
        width: 800
        height: 600
        dataService: dashboardData
        onModeRequested: function(mode) { screen.mode = mode }
    }

    function test_freshness() {
        dashboardData.now = Date.parse("2026-12-15T12:00:00Z")
        dashboardData.snapshots = ({ gold: { value: 3000, asOf: "2026-12-15T11:50:00Z" } })
        dashboardData.failures = ({})
        compare(dashboardData.status("gold", 1800000), "UPDATED")
        compare(dashboardData.status("gold", 300000), "STALE")
        compare(dashboardData.status("news", 300000), "LOADING")
        dashboardData.failures = ({ gold: true, news: true })
        compare(dashboardData.status("gold", 1800000), "OFFLINE - CACHED")
        compare(dashboardData.status("news", 300000), "OFFLINE")
    }

    function test_stock_display() {
        dashboardData.now = Date.parse("2026-12-15T12:05:00Z")
        dashboardData.snapshots = ({ stock: { value: 6948.96, asOf: "2026-12-15T12:00:00Z" } })
        dashboardData.failures = ({})
        const quote = findChild(screen, "quote-stock")
        verify(quote !== null)
        compare(findChild(quote, "quoteTitle").text, "S&P 500  /  index points")
        verify(findChild(quote, "quoteValue").text !== "--")
        const status = findChild(quote, "quoteStatus")
        verify(status.text.indexOf("UPDATED  |  Yahoo Finance (^GSPC)") === 0)
        verify(status.text.indexOf(dashboardData.timeText("2026-12-15T12:00:00Z")) !== -1)
        dashboardData.snapshots = ({})
        dashboardData.failures = ({ stock: true })
        compare(findChild(quote, "quoteValue").text, "--")
        verify(status.text.indexOf("OFFLINE  |  Yahoo Finance (^GSPC)") === 0)
    }

    function test_screen_hotplug_selection() {
        const left = { name: "DP-2" }
        const right = { name: "DP-3" }
        compare(ScreenSelection.authenticationScreen([left, right], "DP-3"), right)
        compare(ScreenSelection.authenticationScreen([left], "DP-3"), left)
        compare(ScreenSelection.authenticationScreen([], "DP-3"), null)
        compare(ScreenSelection.authenticationScreen([left, right], "DP-3"), right)
    }

    function test_mode_controls() {
        screen.mode = 0
        mouseClick(screen, 400, 565)
        compare(screen.mode, 1)
        mouseClick(screen, 504, 565)
        compare(screen.mode, 2)
        mouseMove(screen, 296, 565)
        mouseClick(screen, 296, 565)
        compare(screen.mode, 0)
    }

    function test_photo_rotation_and_fallback() {
        slideshow.active = false
        slideshow.photos = ["file:///first.jpg", "file:///second.jpg"]
        slideshow.index = 0
        compare(slideshow.currentPhoto, "file:///first.jpg")
        slideshow.active = true
        tryCompare(slideshow, "currentPhoto", "file:///second.jpg", 500)
        slideshow.active = false
        const stoppedPhoto = slideshow.currentPhoto
        wait(80)
        compare(slideshow.currentPhoto, stoppedPhoto)
        slideshow.photos = []
        compare(slideshow.currentPhoto, "")

        screen.mode = 0
        screen.wallpaperUrl = "file:///missing-wallpaper.jpg"
        screen.fallbackUrl = "file:///missing-fallback.jpg"
        screen.photoUrl = "file:///missing-photo.jpg"
        const image = findChild(screen, "photoImage")
        tryCompare(image, "fallbackStage", 2, 1000)
        compare(image.source.toString(), screen.fallbackUrl)
        screen.photoUrl = ""
        tryCompare(image, "fallbackStage", 2, 1000)
    }

    function test_photo_image_and_wallpaper_fallback() {
        const wallpaper = Qt.resolvedUrl("../themes/qs-preset-tide/backgrounds/wallpaper.jpg").toString()
        screen.mode = 0
        screen.wallpaperUrl = wallpaper
        screen.photoUrl = "file:///missing-photo.jpg"
        const image = findChild(screen, "photoImage")
        tryCompare(image, "status", Image.Ready, 3000)
        compare(image.source.toString(), wallpaper)
        compare(image.fallbackStage, 1)
        screen.photoUrl = ""
        tryCompare(image, "status", Image.Ready, 3000)
        compare(image.source.toString(), wallpaper)
        compare(image.fallbackStage, 0)
    }
}