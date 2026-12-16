#!/usr/bin/env python3

import json
import math
import sys
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from xml.etree import ElementTree


MAX_BYTES = 1024 * 1024
TIMEOUT = 8
DEFAULT_GOLD_URL = "https://api.gold-api.com/price/XAU"
DEFAULT_STOCK_URL = "https://query1.finance.yahoo.com/v8/finance/chart/%5EGSPC?range=1d&interval=1d"
DEFAULT_NEWS_URL = "https://feeds.bbci.co.uk/news/rss.xml"


def validate_url(url):
    parsed = urlsplit(url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname or parsed.username or parsed.password:
        raise ValueError("Expected an HTTP(S) URL without userinfo")
    return url


class HttpRedirectHandler(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, msg, headers, newurl):
        validate_url(newurl)
        return super().redirect_request(request, fp, code, msg, headers, newurl)


def get_bytes(url):
    request = Request(validate_url(url), headers={"User-Agent": "QuickshellLockDashboard/1.0"})
    with build_opener(HttpRedirectHandler()).open(request, timeout=TIMEOUT) as response:
        data = response.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise ValueError("Response too large")
    return data


def timestamp(value):
    parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if parsed.tzinfo is None:
        raise ValueError("Timestamp has no timezone")
    return parsed.astimezone(timezone.utc).isoformat()


def positive_number(value):
    number = float(value)
    if not math.isfinite(number) or number <= 0:
        raise ValueError("Invalid quote")
    return number


def gold_api(symbol, url=DEFAULT_GOLD_URL):
    data = json.loads(get_bytes(url))
    if data.get("symbol") != symbol or data.get("currency") != "USD":
        raise ValueError("Unexpected quote")
    return {"value": positive_number(data["price"]), "asOf": timestamp(data["updatedAt"])}


def stock_index(url=None):
    custom = url is not None
    url = url or DEFAULT_STOCK_URL
    data = json.loads(get_bytes(url))
    meta = data["chart"]["result"][0]["meta"]
    symbol, instrument, currency = meta.get("symbol"), meta.get("instrumentType"), meta.get("currency")
    if not isinstance(symbol, str) or not symbol or instrument not in ("INDEX", "EQUITY") or not isinstance(currency, str) or len(currency) != 3 or not currency.isascii() or not currency.isalpha():
        raise ValueError("Unexpected stock quote")
    if url == DEFAULT_STOCK_URL and (symbol != "^GSPC" or instrument != "INDEX" or currency != "USD"):
        raise ValueError("Unexpected index quote")
    as_of = datetime.fromtimestamp(positive_number(meta["regularMarketTime"]), timezone.utc).isoformat()
    result = {"value": positive_number(meta["regularMarketPrice"]), "asOf": as_of}
    if custom:
        result.update({"symbol": symbol[:80], "currency": currency.upper(), "instrument": instrument})
    return result


def exchange_rate():
    data = json.loads(get_bytes("https://open.er-api.com/v6/latest/EUR"))
    if data.get("result") != "success" or data.get("base_code") != "EUR":
        raise ValueError("Unexpected exchange rate")
    as_of = datetime.fromtimestamp(data["time_last_update_unix"], timezone.utc).isoformat()
    return {"value": positive_number(data["rates"]["USD"]), "asOf": as_of}


def news(url=DEFAULT_NEWS_URL):
    document = ElementTree.fromstring(get_bytes(url))
    stories = []
    atom = document.tag == "{http://www.w3.org/2005/Atom}feed"
    entries = document.findall("{http://www.w3.org/2005/Atom}entry") if atom else document.findall("./channel/item")
    for item in entries:
        title_tag = item.find("{http://www.w3.org/2005/Atom}title" if atom else "title")
        title = " ".join("".join(title_tag.itertext()).split()) if title_tag is not None else ""
        date = (item.findtext("{http://www.w3.org/2005/Atom}published") or item.findtext("{http://www.w3.org/2005/Atom}updated") or "") if atom else (item.findtext("pubDate") or "")
        if not title or not date:
            continue
        try:
            published = datetime.fromisoformat(date.replace("Z", "+00:00")) if atom else parsedate_to_datetime(date)
            if published.tzinfo is None:
                continue
            published = published.astimezone(timezone.utc).isoformat()
        except (ValueError, TypeError, OverflowError):
            continue
        stories.append({"title": title[:300], "published": published})
        if len(stories) == 5:
            break
    if not stories:
        raise ValueError("No news stories")
    return {"stories": stories, "asOf": datetime.now(timezone.utc).isoformat()}


def attempt(function):
    try:
        return {"ok": True, "data": function()}
    except Exception:
        return {"ok": False}


def main(config=None):
    config = config or {}
    stock_url = config.get("stock") or ""
    gold_url = config.get("gold") or ""
    news_url = config.get("news") or ""
    tasks = {
        "stock": (lambda: stock_index(stock_url)) if stock_url else stock_index,
        "gold": (lambda: gold_api("XAU", gold_url)) if gold_url else (lambda: gold_api("XAU")),
        "usd": exchange_rate,
        "news": (lambda: news(news_url)) if news_url else news,
    }
    with ThreadPoolExecutor(max_workers=len(tasks)) as executor:
        futures = {name: executor.submit(attempt, function) for name, function in tasks.items()}
        result = {name: future.result() for name, future in futures.items()}
    json.dump(result, sys.stdout, allow_nan=False)


if __name__ == "__main__":
    try:
        config = json.load(sys.stdin)
        if not isinstance(config, dict):
            config = {}
    except (ValueError, OSError):
        config = {}
    main(config)