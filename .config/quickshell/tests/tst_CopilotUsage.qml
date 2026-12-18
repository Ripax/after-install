import QtQuick
import QtTest
import "../services" as Services

TestCase {
    name: "CopilotUsage"

    Component { id: serviceComponent; Services.CopilotUsageState {} }
    property var service

    function init() { service = serviceComponent.createObject(this) }
    function cleanup() { service.destroy() }

    function payload(item) {
        item.name = "premium_interactions"
        return JSON.stringify({ success: true, usage: [item] })
    }

    function test_fractional_values_and_stale_failure() {
        service.acceptResult(payload({ used: 496.7, limit: 2000, remaining: 1503.3, remaining_percentage: 75.17 }), 0)
        verify(service.fresh)
        compare(service.quota.used, 496.7)
        compare(service.quota.limit, 2000)
        compare(service.quota.remaining, 1503.3)
        compare(service.usedPercentage, 25)
        verify(service.hasPercentage)
        service.acceptResult("invalid", 1)
        verify(!service.fresh)
        compare(service.quota.remaining, 1503.3)
    }

    function test_zero_missing_and_unlimited() {
        service.acceptResult(payload({ used: 0, limit: 0, remaining: 0, unlimited: true }), 0)
        compare(service.valueText(service.quota.used), "0")
        verify(!service.hasPercentage)
        verify(service.quota.unlimited)
        compare(service.valueText(null), "Unavailable")
        service.acceptResult(payload({ used: 1.5, limit: 3 }), 0)
        compare(service.usedPercentage, 50)
        verify(service.hasPercentage)
    }
}