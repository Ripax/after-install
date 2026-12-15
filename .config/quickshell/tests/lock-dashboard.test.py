import importlib.util
import io
import json
import unittest
from pathlib import Path
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "lock_dashboard", Path(__file__).resolve().parents[1] / "services" / "lock-dashboard.py"
)
dashboard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dashboard)


class LockDashboardTest(unittest.TestCase):
    def test_stock_index_metadata_and_timestamp(self):
        meta = {"symbol": "^GSPC", "instrumentType": "INDEX", "currency": "USD",
                "regularMarketPrice": 6948.96, "regularMarketTime": 1797336000}
        response = {"chart": {"result": [{"meta": meta}]}}
        with patch.object(dashboard, "get_bytes", return_value=json.dumps(response).encode()):
            self.assertEqual(dashboard.stock_index(), {
                "value": 6948.96, "asOf": "2026-12-15T12:00:00+00:00"
            })
        meta["instrumentType"] = "EQUITY"
        with patch.object(dashboard, "get_bytes", return_value=json.dumps(response).encode()):
            with self.assertRaises(ValueError):
                dashboard.stock_index()
        with patch.object(dashboard, "get_bytes", side_effect=OSError("offline")):
            self.assertEqual(dashboard.attempt(dashboard.stock_index), {"ok": False})

    def test_bad_stock_response_does_not_hide_other_feeds(self):
        output = io.StringIO()
        with patch.object(dashboard, "stock_index", side_effect=ValueError("bad data")), \
             patch.object(dashboard, "gold_api", return_value={"value": 3000}), \
             patch.object(dashboard, "exchange_rate", return_value={"value": 1.1}), \
             patch.object(dashboard, "news", return_value={"stories": []}), \
             patch("sys.stdout", output):
            dashboard.main()
        result = json.loads(output.getvalue())
        self.assertFalse(result["stock"]["ok"])
        self.assertTrue(all(result[name]["ok"] for name in ("gold", "usd", "news")))

    def test_quote_checks_symbol_currency_and_timestamp(self):
        quote = {"symbol": "XAU", "currency": "USD", "price": 3000.5,
                 "updatedAt": "2026-12-15T12:00:00Z"}
        with patch.object(dashboard, "get_bytes", return_value=json.dumps(quote).encode()):
            self.assertEqual(dashboard.gold_api("XAU"), {
                "value": 3000.5, "asOf": "2026-12-15T12:00:00+00:00"
            })
        quote["currency"] = "EUR"
        with patch.object(dashboard, "get_bytes", return_value=json.dumps(quote).encode()):
            with self.assertRaises(ValueError):
                dashboard.gold_api("XAU")
        for value in (0, -1, float("nan"), float("inf")):
            with self.assertRaises(ValueError):
                dashboard.positive_number(value)
        with self.assertRaises(ValueError):
            dashboard.timestamp("2026-12-15T12:00:00")

    def test_news_limits_and_dates(self):
        item = "<item><title>Example &amp; story</title><pubDate>Tue, 15 Dec 2026 10:00:00 GMT</pubDate></item>"
        feed = ("<rss><channel>" + item * 7 + "</channel></rss>").encode()
        with patch.object(dashboard, "get_bytes", return_value=feed):
            stories = dashboard.news()["stories"]
        self.assertEqual(len(stories), 5)
        self.assertEqual(stories[0]["title"], "Example & story")
        self.assertEqual(stories[0]["published"], "2026-12-15T10:00:00+00:00")

    def test_failures_do_not_hide_other_feeds(self):
        output = io.StringIO()
        with patch.object(dashboard, "stock_index", return_value={"value": 123}), \
             patch.object(dashboard, "gold_api", side_effect=OSError("offline")), \
             patch.object(dashboard, "exchange_rate", return_value={"value": 1.1}), \
             patch.object(dashboard, "news", side_effect=ValueError("bad feed")), \
             patch("sys.stdout", output):
            dashboard.main()
        result = json.loads(output.getvalue())
        self.assertTrue(result["stock"]["ok"])
        self.assertFalse(result["gold"]["ok"])
        self.assertTrue(result["usd"]["ok"])
        self.assertFalse(result["news"]["ok"])


if __name__ == "__main__":
    unittest.main()