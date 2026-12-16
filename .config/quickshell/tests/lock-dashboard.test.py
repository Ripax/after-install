import importlib.util
import io
import json
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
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

    def test_atom_feed_and_custom_url(self):
        feed = b'''<feed xmlns="http://www.w3.org/2005/Atom">
            <entry><title>First &amp; second</title><updated>2026-12-15T12:00:00Z</updated></entry>
            <entry><title>Missing timezone</title><published>2026-12-15T12:00:00</published></entry>
            </feed>'''
        with patch.object(dashboard, "get_bytes", return_value=feed) as fetch:
            result = dashboard.news("https://example.test/atom")
        fetch.assert_called_once_with("https://example.test/atom")
        self.assertEqual(result["stories"], [{"title": "First & second", "published": "2026-12-15T12:00:00+00:00"}])

    def test_custom_stock_and_gold_formats(self):
        meta = {"symbol": "ACME", "instrumentType": "EQUITY", "currency": "EUR",
                "regularMarketPrice": 123.45, "regularMarketTime": 1797336000}
        response = {"chart": {"result": [{"meta": meta}]}}
        with patch.object(dashboard, "get_bytes", return_value=json.dumps(response).encode()) as fetch:
            result = dashboard.stock_index("https://example.test/chart/ACME")
        fetch.assert_called_once_with("https://example.test/chart/ACME")
        self.assertEqual(result, {"value": 123.45, "asOf": "2026-12-15T12:00:00+00:00",
                                  "symbol": "ACME", "instrument": "EQUITY", "currency": "EUR"})
        quote = {"symbol": "XAU", "currency": "USD", "price": 3000, "updatedAt": "2026-12-15T12:00:00Z"}
        with patch.object(dashboard, "get_bytes", return_value=json.dumps(quote).encode()) as fetch:
            self.assertEqual(dashboard.gold_api("XAU", "https://example.test/gold")["value"], 3000)
        fetch.assert_called_once_with("https://example.test/gold")

    def test_configured_sources_are_independent(self):
        output = io.StringIO()
        config = {"stock": "https://example.test/stock", "gold": "https://example.test/gold",
                  "news": "https://example.test/news"}
        with patch.object(dashboard, "stock_index", return_value={"value": 2}) as stock, \
             patch.object(dashboard, "gold_api", side_effect=ValueError("bad")) as gold, \
             patch.object(dashboard, "news", return_value={"stories": []}) as news, \
             patch.object(dashboard, "exchange_rate", return_value={"value": 1}), \
             patch("sys.stdout", output):
            dashboard.main(config)
        stock.assert_called_once_with(config["stock"])
        gold.assert_called_once_with("XAU", config["gold"])
        news.assert_called_once_with(config["news"])
        result = json.loads(output.getvalue())
        self.assertFalse(result["gold"]["ok"])
        self.assertTrue(all(result[name]["ok"] for name in ("stock", "usd", "news")))

    def test_only_http_urls_without_userinfo(self):
        for url in ("file:///etc/passwd", "ftp://example.test/feed", "https://user:secret@example.test/feed", "https:///missing"):
            with self.assertRaises(ValueError):
                dashboard.validate_url(url)
        self.assertEqual(dashboard.validate_url("https://example.test/feed?a=1"), "https://example.test/feed?a=1")

    def test_custom_sources_over_http(self):
        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                responses = {
                    "/news": b"<rss><channel><item><title>Local news</title><pubDate>Tue, 15 Dec 2026 10:00:00 GMT</pubDate></item></channel></rss>",
                    "/gold": json.dumps({"symbol": "XAU", "currency": "USD", "price": 3000, "updatedAt": "2026-12-15T12:00:00Z"}).encode(),
                    "/stock": json.dumps({"chart": {"result": [{"meta": {"symbol": "ACME", "instrumentType": "EQUITY", "currency": "USD", "regularMarketPrice": 123, "regularMarketTime": 1797336000}}]}}).encode(),
                }
                body = responses.get(self.path, b"")
                self.send_response(200 if body else 404)
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, format, *args):
                pass

        server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            base = f"http://127.0.0.1:{server.server_port}"
            output = io.StringIO()
            with patch.object(dashboard, "exchange_rate", return_value={"value": 1}), patch("sys.stdout", output):
                dashboard.main({name: base + "/" + name for name in ("news", "gold", "stock")})
            result = json.loads(output.getvalue())
            self.assertTrue(all(result[name]["ok"] for name in ("news", "gold", "stock", "usd")))
            self.assertEqual(result["stock"]["data"]["symbol"], "ACME")
            self.assertEqual(result["news"]["data"]["stories"][0]["title"], "Local news")
        finally:
            server.shutdown()
            server.server_close()
            thread.join()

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