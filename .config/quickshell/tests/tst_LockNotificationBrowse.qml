import QtQuick
import QtTest
import "../lock_screen" as Lock

TestCase {
    id: testCase
    name: "LockNotificationBrowse"
    when: windowShown
    visible: true
    width: 400
    height: 500

    Lock.NotificationBrowse {
        id: browser
        width: 350
        notifications: [{ appName: "Mail", summary: "<b>Private</b>", body: "First\u202e message" },
                        { appName: "Chat", summary: "Second", body: "Message" }]
    }

    function init() {
        browser.openMode = false
        browser.notifications = [{ appName: "Mail", summary: "<b>Private</b>", body: "First\u202e message" },
                                 { appName: "Chat", summary: "Second", body: "Message" }]
    }

    function test_privacy_navigation_and_live_updates() {
        const loader = findChild(browser, "notification-browser-loader")
        verify(!loader.active)
        compare(loader.item, null)
        browser.openMode = true
        verify(loader.active)
        compare(findChild(browser, "notification-summary").text, "<b>Private</b>")
        compare(findChild(browser, "notification-summary").textFormat, Text.PlainText)
        compare(findChild(browser, "notification-body").text, "First message")
        mouseClick(findChild(browser, "notification-next"))
        compare(findChild(browser, "notification-summary").text, "Second")
        browser.notifications = [{ appName: "New", summary: "Updated", body: "Live" }]
        compare(findChild(browser, "notification-summary").text, "Updated")
        browser.openMode = false
        compare(loader.item, null)
        wait(0)
        verify(!findChild(browser, "notification-body"))
        browser.openMode = true
        compare(findChild(browser, "notification-summary").text, "Updated")
    }

    function test_limits() {
        const entries = []
        for (let index = 0; index < 60; index++)
            entries.push({ appName: "a".repeat(200), summary: "s".repeat(400), body: "b".repeat(2100) })
        browser.notifications = entries
        browser.openMode = true
        compare(findChild(browser, "notification-app").text.length, 120)
        compare(findChild(browser, "notification-summary").text.length, 300)
        compare(findChild(browser, "notification-body").text.length, 2000)
        compare(findChild(browser, "notification-position").text, "1 / 50")
    }
}