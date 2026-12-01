#!/usr/bin/env python3

import json
import sys
from datetime import datetime
from urllib.parse import urlencode
from urllib.request import urlopen


def get_json(url, timeout):
    with urlopen(url, timeout=timeout) as response:
        return json.load(response)


def weather_details(code):
    if code == 0:
        return "113", "Clear"
    if code in (1, 2):
        return "116", "Partly cloudy"
    if code == 3:
        return "122", "Overcast"
    if code in (45, 48):
        return "143", "Fog"
    if code in (51, 53, 55, 61, 63, 80, 81):
        return "296", "Rain"
    if code in (56, 57, 66, 67):
        return "311", "Freezing rain"
    if code in (65, 82):
        return "308", "Heavy rain"
    if code in (71, 73, 75, 77, 85, 86):
        return "338", "Snow"
    if code in (95, 96, 99):
        return "389", "Thunderstorm"
    return "122", "Cloudy"


def fallback_report():
    location = get_json("https://ipwho.is/", 5)
    if not location.get("success"):
        raise ValueError("Location lookup failed")

    params = urlencode({
        "latitude": location["latitude"],
        "longitude": location["longitude"],
        "current": "temperature_2m,relative_humidity_2m,apparent_temperature,weather_code,wind_speed_10m",
        "daily": "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max",
        "timezone": "auto",
        "forecast_days": 3,
    })
    report = get_json("https://api.open-meteo.com/v1/forecast?" + params, 8)
    current = report["current"]
    daily = report["daily"]
    code, description = weather_details(current["weather_code"])
    days = []
    for index, date in enumerate(daily["time"]):
        day_code, _ = weather_details(daily["weather_code"][index])
        days.append({
            "date": date,
            "mintempC": str(daily["temperature_2m_min"][index]),
            "maxtempC": str(daily["temperature_2m_max"][index]),
            "astronomy": [{
                "sunrise": datetime.fromisoformat(daily["sunrise"][index]).strftime("%I:%M %p"),
                "sunset": datetime.fromisoformat(daily["sunset"][index]).strftime("%I:%M %p"),
            }],
            "hourly": [{
                "weatherCode": day_code,
                "chanceofrain": str(daily["precipitation_probability_max"][index]),
            }],
        })
    return {
        "current_condition": [{
            "temp_C": str(current["temperature_2m"]),
            "FeelsLikeC": str(current["apparent_temperature"]),
            "humidity": str(current["relative_humidity_2m"]),
            "windspeedKmph": str(current["wind_speed_10m"]),
            "weatherCode": code,
            "weatherDesc": [{"value": description}],
        }],
        "nearest_area": [{"areaName": [{"value": location.get("city") or ""}]}],
        "weather": days,
    }


def main():
    try:
        report = get_json("https://wttr.in?format=j1", 3)
        if not report.get("current_condition"):
            raise ValueError("Missing current weather")
    except (OSError, ValueError, KeyError):
        report = fallback_report()
    json.dump(report, sys.stdout)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, IndexError):
        sys.exit(1)