#!/usr/bin/env python3

import json
import math
import sys
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from urllib.request import Request, urlopen
from xml.etree import ElementTree


MAX_BYTES = 1024 * 1024
TIMEOUT = 8


def get_bytes(url):
    request = Request(url, headers={"User-Agent": "QuickshellLockDashboard/1.0"})
    with urlopen(request, timeout=TIMEOUT) as response:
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


def gold_api(symbol):
    data = json.loads(get_bytes("https://api.gold-api.com/price/" + symbol))
    if data.get("symbol") != symbol or data.get("currency") != "USD":
        raise ValueError("Unexpected quote")
    return {"value": positive_number(data["price"]), "asOf": timestamp(data["updatedAt"])}


def stock_index():
    data = json.loads(get_bytes("https://query1.finance.yahoo.com/v8/finance/chart/%5EGSPC?range=1d&interval=1d"))
    meta = data["chart"]["result"][0]["meta"]
    if meta.get("symbol") != "^GSPC" or meta.get("instrumentType") != "INDEX" or meta.get("currency") != "USD":
        raise ValueError("Unexpected index quote")
    as_of = datetime.fromtimestamp(positive_number(meta["regularMarketTime"]), timezone.utc).isoformat()
    return {"value": positive_number(meta["regularMarketPrice"]), "asOf": as_of}


def exchange_rate():
    data = json.loads(get_bytes("https://open.er-api.com/v6/latest/EUR"))
    if data.get("result") != "success" or data.get("base_code") != "EUR":
        raise ValueError("Unexpected exchange rate")
    as_of = datetime.fromtimestamp(data["time_last_update_unix"], timezone.utc).isoformat()
    return {"value": positive_number(data["rates"]["USD"]), "asOf": as_of}


def news():
    document = ElementTree.fromstring(get_bytes("https://feeds.bbci.co.uk/news/rss.xml"))
    stories = []
    for item in document.findall("./channel/item"):
        title = " ".join((item.findtext("title") or "").split())
        date = item.findtext("pubDate") or ""
        if not title or not date:
            continue
        try:
            published = parsedate_to_datetime(date)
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


def main():
    tasks = {
        "stock": stock_index,
        "gold": lambda: gold_api("XAU"),
        "usd": exchange_rate,
        "news": news,
    }
    with ThreadPoolExecutor(max_workers=len(tasks)) as executor:
        futures = {name: executor.submit(attempt, function) for name, function in tasks.items()}
        result = {name: future.result() for name, future in futures.items()}
    json.dump(result, sys.stdout, allow_nan=False)


if __name__ == "__main__":
    main()