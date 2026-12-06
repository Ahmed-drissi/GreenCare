"""5-day external weather forecast fetcher using httpx (Open-Meteo or OpenWeatherMap)."""

from __future__ import annotations

from datetime import date, timedelta
from typing import Any

import httpx

from app.core.config import Settings, get_settings


def _fallback_forecast(days: int = 5) -> dict[str, Any]:
    today = date.today()
    patterns = [
        (26.4, 16.8, 0.0, 58.0, 4.3),
        (27.8, 17.4, 0.0, 54.0, 4.7),
        (24.1, 15.9, 6.2, 74.0, 2.9),
        (25.0, 16.2, 1.4, 66.0, 3.6),
        (28.3, 18.0, 0.0, 52.0, 5.0),
    ]
    forecast_days: list[dict[str, Any]] = []
    for idx in range(days):
        t_max, t_min, rain_mm, hum, et0 = patterns[idx % len(patterns)]
        forecast_days.append(
            {
                "date": (today + timedelta(days=idx)).isoformat(),
                "temp_max_c": t_max,
                "temp_min_c": t_min,
                "precipitation_mm": rain_mm,
                "humidity_mean_pct": hum,
                "et0_mm": et0,
            }
        )
    return {"source": "fallback", "days": forecast_days}


async def fetch_5day_forecast(
    lat: float | None = None,
    lon: float | None = None,
    settings: Settings | None = None,
) -> dict[str, Any]:
    """Fetch 5-day weather forecast via OpenWeatherMap (if key set) or Open-Meteo."""
    cfg = settings or get_settings()
    target_lat = lat if lat is not None else cfg.GREENHOUSE_LAT
    target_lon = lon if lon is not None else cfg.GREENHOUSE_LON

    if cfg.WEATHER_API_KEY:
        try:
            async with httpx.AsyncClient(timeout=5.0) as client:
                resp = await client.get(
                    "https://api.openweathermap.org/data/2.5/forecast",
                    params={
                        "lat": target_lat,
                        "lon": target_lon,
                        "appid": cfg.WEATHER_API_KEY,
                        "units": "metric",
                    },
                )
                resp.raise_for_status()
                raw = resp.json()
                buckets: dict[str, list[dict[str, Any]]] = {}
                for item in raw.get("list", []):
                    day_key = str(item.get("dt_txt", ""))[:10]
                    if day_key:
                        buckets.setdefault(day_key, []).append(item)
                days_out: list[dict[str, Any]] = []
                for day_key in sorted(buckets.keys())[:5]:
                    entries = buckets[day_key]
                    temps = [float(e["main"]["temp"]) for e in entries]
                    hums = [float(e["main"]["humidity"]) for e in entries]
                    rain_mm = sum(float(e.get("rain", {}).get("3h", 0.0)) for e in entries)
                    t_max = max(temps)
                    t_min = min(temps)
                    hum_mean = sum(hums) / len(hums)
                    et0 = max(1.2, round(0.18 * max(t_max, 12.0) * (1.0 - hum_mean / 150.0), 2))
                    days_out.append(
                        {
                            "date": day_key,
                            "temp_max_c": round(t_max, 1),
                            "temp_min_c": round(t_min, 1),
                            "precipitation_mm": round(rain_mm, 1),
                            "humidity_mean_pct": round(hum_mean, 1),
                            "et0_mm": et0,
                        }
                    )
                if days_out:
                    return {"source": "openweathermap", "days": days_out}
        except Exception:
            pass

    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            resp = await client.get(
                "https://api.open-meteo.com/v1/forecast",
                params={
                    "latitude": target_lat,
                    "longitude": target_lon,
                    "daily": (
                        "temperature_2m_max,temperature_2m_min,precipitation_sum,"
                        "relative_humidity_2m_mean,et0_fao_evapotranspiration"
                    ),
                    "forecast_days": 5,
                    "timezone": "auto",
                },
            )
            resp.raise_for_status()
            daily = resp.json().get("daily", {})
            dates = daily.get("time", [])
            t_max_list = daily.get("temperature_2m_max", [])
            t_min_list = daily.get("temperature_2m_min", [])
            precip_list = daily.get("precipitation_sum", [])
            hum_list = daily.get("relative_humidity_2m_mean", [])
            et0_list = daily.get("et0_fao_evapotranspiration", [])
            days_out = []
            for idx, day_str in enumerate(dates[:5]):
                days_out.append(
                    {
                        "date": day_str,
                        "temp_max_c": round(float(t_max_list[idx]), 1),
                        "temp_min_c": round(float(t_min_list[idx]), 1),
                        "precipitation_mm": round(float(precip_list[idx]), 1),
                        "humidity_mean_pct": round(float(hum_list[idx]), 1),
                        "et0_mm": round(float(et0_list[idx]), 2),
                    }
                )
            if days_out:
                return {"source": "open-meteo", "days": days_out}
    except Exception:
        pass

    return _fallback_forecast(days=5)
