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
    }

    readonly property string firstPhoto: Qt.resolvedUrl("../themes/qs-preset-tide/backgrounds/wallpaper.jpg").toString()
    readonly property string secondPhoto: Qt.resolvedUrl("../themes/qs-preset-forest/backgrounds/wallpaper.jpg").toString()

    function photoLayer() { return findChild(screen, "photoLayer") }
    function photoImage(index) { return findChild(screen, "photoImage" + index) }
    function currentImage() {
        const index = photoLayer().currentIndex
        return index < 0 ? null : photoImage(index)
    }
    function waitForPhoto(url) {
        tryVerify(function() {
            const image = currentImage()
            return image !== null && image.status === Image.Ready && image.source.toString() === url
                && !photoLayer().transitioning
        }, 20000)
    }

    function init() {
        screen.mode = 2
        screen.photoUrl = ""
        screen.wallpaperUrl = ""
        screen.fallbackUrl = ""
        tryCompare(photoLayer(), "currentIndex", -1, 1000)
        wait(20)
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
        dashboardData.stockUrl = ""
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

    function test_widget_order_and_visibility() {
        screen.mode = 1
        screen.widgetLayout = [
            { id: "news", visible: true }, { id: "calendar", visible: false },
            { id: "player", visible: true }, { id: "power", visible: true }
        ]
        const news = findChild(screen, "widget-news")
        const calendar = findChild(screen, "panel-calendar")
        const player = findChild(screen, "panel-player")
        const power = findChild(screen, "panel-power")
        verify(news.visible)
        verify(!calendar.visible)
        verify(news.y + news.height <= power.y)
        compare(player.x + player.width / 2, screen.width / 2)
        compare(player.y + player.height, screen.height - screen.cornerMargin)
        verify(findChild(screen, "lock-dashboard").height <= player.y)
        screen.widgetLayout = []
        verify(!calendar.visible)
        verify(news.visible)
    }

    function test_custom_stock_display() {
        dashboardData.stockUrl = "https://example.test/chart"
        dashboardData.snapshots = ({ stock: { value: 123, symbol: "ACME", instrument: "EQUITY", currency: "EUR", asOf: "2026-12-15T12:00:00Z" } })
        const quote = findChild(screen, "quote-stock")
        compare(findChild(quote, "quoteTitle").text, "ACME  /  EUR / share")
        verify(findChild(quote, "quoteStatus").text.indexOf("Custom feed") !== -1)
        dashboardData.stockUrl = ""
    }

    function test_screen_hotplug_selection() {
        const left = { name: "DP-2" }
        const right = { name: "DP-3" }
        compare(ScreenSelection.authenticationScreen([left, right], "DP-3"), right)
        compare(ScreenSelection.authenticationScreen([left], "DP-3"), left)
        compare(ScreenSelection.authenticationScreen([], "DP-3"), null)
        compare(ScreenSelection.authenticationScreen([left, right], "DP-3"), right)
    }

    function test_mode_background_and_no_controls() {
        screen.mode = 0
        screen.photoUrl = firstPhoto
        waitForPhoto(firstPhoto)
        compare(screen.color, Qt.rgba(0, 0, 0, 1))
        mouseClick(screen, 400, 565)
        compare(screen.mode, 0)
        screen.mode = 1
        compare(screen.color, Qt.rgba(0, 0, 0, 0))
        tryCompare(photoLayer(), "currentIndex", -1, 1000)
        compare(photoImage(0).source.toString(), "")
        compare(photoImage(1).source.toString(), "")
        mouseClick(screen, 504, 565)
        compare(screen.mode, 1)
        screen.mode = 2
        compare(screen.color, Qt.rgba(0, 0, 0, 1))
        mouseMove(screen, 296, 565)
        mouseClick(screen, 296, 565)
        compare(screen.mode, 2)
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
        tryCompare(photoLayer(), "fallbackStage", 3, 3000)
        compare(photoLayer().currentIndex, -1)
        compare(photoLayer().pendingIndex, -1)
        screen.photoUrl = ""
        wait(100)
        tryCompare(photoLayer(), "fallbackStage", 3, 3000)
    }

    function test_photo_image_and_wallpaper_fallback() {
        screen.mode = 0
        screen.wallpaperUrl = firstPhoto
        screen.photoUrl = "file:///missing-photo.jpg"
        waitForPhoto(firstPhoto)
        compare(photoLayer().fallbackStage, 1)
        screen.photoUrl = ""
        tryCompare(photoLayer(), "fallbackStage", 0, 1000)
        compare(currentImage().source.toString(), firstPhoto)
    }

    function test_photo_crossfade_and_rapid_changes() {
        screen.mode = 0
        screen.photoUrl = firstPhoto
        waitForPhoto(firstPhoto)
        const oldImage = currentImage()
        screen.photoUrl = secondPhoto
        tryVerify(function() { return photoLayer().transitioning }, 3000)
        const incoming = photoImage(photoLayer().pendingIndex)
        compare(incoming.status, Image.Ready)
        compare(oldImage.opacity, 1)
        tryVerify(function() { return incoming.opacity > 0 && incoming.opacity < 1 }, 1000)
        compare(oldImage.opacity, 1)
        screen.photoUrl = firstPhoto
        waitForPhoto(firstPhoto)
        compare(currentImage().opacity, 1)
        compare(photoLayer().pendingIndex, -1)
    }

    function test_photo_fallback_preserves_current_until_ready() {
        screen.mode = 0
        screen.photoUrl = firstPhoto
        waitForPhoto(firstPhoto)
        const oldImage = currentImage()
        screen.photoUrl = "file:///missing-photo.jpg"
        screen.wallpaperUrl = "file:///missing-wallpaper.jpg"
        screen.fallbackUrl = secondPhoto
        tryVerify(function() { return photoLayer().transitioning }, 3000)
        compare(currentImage(), oldImage)
        compare(oldImage.opacity, 1)
        compare(photoImage(photoLayer().pendingIndex).status, Image.Ready)
        compare(photoLayer().fallbackStage, 2)
        waitForPhoto(secondPhoto)
    }

    function test_initial_fallback_and_empty_urls() {
        screen.mode = 0
        screen.fallbackUrl = firstPhoto
        waitForPhoto(firstPhoto)
        compare(photoLayer().fallbackStage, 2)
        screen.fallbackUrl = ""
        wait(100)
        compare(currentImage().source.toString(), firstPhoto)
    }

    function test_failed_replacement_keeps_current() {
        screen.mode = 0
        screen.photoUrl = firstPhoto
        waitForPhoto(firstPhoto)
        const oldImage = currentImage()
        screen.photoUrl = "file:///missing-photo.jpg"
        screen.wallpaperUrl = "file:///missing-wallpaper.jpg"
        screen.fallbackUrl = "file:///missing-fallback.jpg"
        tryCompare(photoLayer(), "fallbackStage", 3, 3000)
        compare(photoLayer().pendingIndex, -1)
        compare(currentImage(), oldImage)
        compare(oldImage.opacity, 1)
        compare(oldImage.status, Image.Ready)
    }

    function test_mode_change_during_fade() {
        screen.mode = 0
        screen.photoUrl = firstPhoto
        waitForPhoto(firstPhoto)
        screen.photoUrl = secondPhoto
        tryVerify(function() { return photoLayer().transitioning }, 3000)
        screen.mode = 1
        tryCompare(photoLayer(), "currentIndex", -1, 1000)
        verify(!photoLayer().transitioning)
        compare(photoImage(0).source.toString(), "")
        compare(photoImage(1).source.toString(), "")
        screen.mode = 0
        waitForPhoto(secondPhoto)
    }
}