import importlib.util
import io
import json
import unittest
from pathlib import Path
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "weather_report", Path(__file__).resolve().parents[1] / "services" / "weather-report.py"
)
weather_report = importlib.util.module_from_spec(spec)
spec.loader.exec_module(weather_report)


class WeatherReportTest(unittest.TestCase):
    def test_fallback_preserves_current_and_forecast_fields(self):
        location = {"success": True, "latitude": 0, "longitude": 0, "city": "Example"}
        forecast = {
            "current": {
                "temperature_2m": 0,
                "apparent_temperature": -1,
                "relative_humidity_2m": 0,
                "wind_speed_10m": 0,
                "weather_code": 0,
            },
            "daily": {
                "time": ["2026-12-01", "2026-12-02", "2026-12-03"],
                "temperature_2m_min": [0, -1, -2],
                "temperature_2m_max": [3, 4, 5],
                "weather_code": [0, 63, 95],
                "sunrise": ["2026-12-01T07:00", "2026-12-02T07:01", "2026-12-03T07:02"],
                "sunset": ["2026-12-01T17:00", "2026-12-02T17:01", "2026-12-03T17:02"],
                "precipitation_probability_max": [0, 50, 90],
            },
        }
        with patch.object(weather_report, "get_json", side_effect=[OSError(), location, forecast]):
            output = io.StringIO()
            with patch("sys.stdout", output):
                weather_report.main()
        report = json.loads(output.getvalue())
        current = report["current_condition"][0]
        self.assertEqual(current["temp_C"], "0")
        self.assertEqual(current["humidity"], "0")
        self.assertEqual(current["windspeedKmph"], "0")
        self.assertEqual(current["weatherCode"], "113")
        self.assertEqual(report["nearest_area"][0]["areaName"][0]["value"], "Example")
        self.assertEqual(len(report["weather"]), 3)
        self.assertEqual(report["weather"][0]["astronomy"][0]["sunrise"], "07:00 AM")
        self.assertEqual(report["weather"][1]["hourly"][0]["weatherCode"], "296")
        self.assertEqual(report["weather"][2]["hourly"][0]["chanceofrain"], "90")

    def test_successful_wttr_report_is_preserved(self):
        report = {"current_condition": [{"temp_C": "12"}], "weather": []}
        with patch.object(weather_report, "get_json", return_value=report) as request:
            output = io.StringIO()
            with patch("sys.stdout", output):
                weather_report.main()
        self.assertEqual(json.loads(output.getvalue()), report)
        self.assertEqual(request.call_count, 1)


if __name__ == "__main__":
    unittest.main()