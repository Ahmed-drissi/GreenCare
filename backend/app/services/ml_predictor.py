"""Predictive Water-Need ML Engine using scikit-learn GradientBoostingRegressor."""

from __future__ import annotations

import threading
import time
from typing import Any

import numpy as np
from sklearn.ensemble import GradientBoostingRegressor
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score
from sklearn.model_selection import train_test_split

from app.core.firebase import DataStore, get_datastore, raw_soil_to_moisture_percent

FEATURE_NAMES = [
    "soil_moisture_pct",
    "air_temp_c",
    "air_humidity_pct",
    "forecast_temp_max_c",
    "forecast_rain_mm",
    "forecast_et0_mm",
    "is_adult_stage",
    "plant_count",
]


class WaterNeedPredictor:
    """Agronomic irrigation predictor trained on FAO-56 Penman-Monteith dynamics."""

    def __init__(self) -> None:
        self._model = GradientBoostingRegressor(
            n_estimators=140,
            learning_rate=0.07,
            max_depth=4,
            random_state=42,
        )
        self._metrics: dict[str, Any] = {}
        self._train()

    def _generate_training_data(self, n_samples: int = 1200) -> tuple[np.ndarray, np.ndarray]:
        rng = np.random.default_rng(42)
        soil_moisture = rng.uniform(18.0, 82.0, n_samples)
        air_temp = rng.uniform(18.0, 34.0, n_samples)
        air_humidity = rng.uniform(40.0, 85.0, n_samples)
        temp_max = np.clip(air_temp + rng.uniform(1.0, 5.5, n_samples), 19.0, 39.0)
        rain_mm = np.where(rng.random(n_samples) < 0.25, rng.uniform(0.5, 14.0, n_samples), 0.0)
        et0_mm = np.clip(0.16 * temp_max - 0.03 * air_humidity + rng.normal(1.2, 0.25, n_samples), 1.0, 7.5)
        is_adult = rng.integers(0, 2, n_samples).astype(float)
        plant_count = rng.integers(6, 28, n_samples).astype(float)

        # Agronomic target: water needed in mL/day for the zone
        kc = 0.72 + 0.35 * is_adult  # Crop coefficient: seedlings vs adult canopy
        target_moisture = 62.0
        moisture_deficit = np.maximum(0.0, target_moisture - soil_moisture)
        # Daily crop evapotranspiration demand (mL per plant) + deficit replenishment - effective rain
        per_plant_et_ml = et0_mm * kc * 42.0 * (1.0 + np.maximum(0.0, air_temp - 24.0) * 0.03)
        deficit_ml = moisture_deficit * 38.0
        effective_rain_ml = rain_mm * plant_count * 12.0
        noise = rng.normal(0.0, 65.0, n_samples)

        y = np.clip(per_plant_et_ml * plant_count + deficit_ml - effective_rain_ml + noise, 0.0, 12000.0)
        X = np.column_stack(
            [soil_moisture, air_temp, air_humidity, temp_max, rain_mm, et0_mm, is_adult, plant_count]
        )
        return X, y

    def _train(self) -> None:
        X, y = self._generate_training_data(n_samples=1200)
        X_train, X_test, y_train, y_test = train_test_split(X, y, test_size=0.2, random_state=42)
        self._model.fit(X_train, y_train)
        preds = self._model.predict(X_test)

        importances = {
            name: round(float(imp), 4)
            for name, imp in zip(FEATURE_NAMES, self._model.feature_importances_)
        }
        self._metrics = {
            "model_type": "GradientBoostingRegressor (FAO-56 + Soil Deficit)",
            "n_samples": int(len(X)),
            "train_size": int(len(X_train)),
            "test_size": int(len(X_test)),
            "r2_score": round(float(r2_score(y_test, preds)), 4),
            "mae_ml": round(float(mean_absolute_error(y_test, preds)), 2),
            "rmse_ml": round(float(np.sqrt(mean_squared_error(y_test, preds))), 2),
            "feature_importances": importances,
            "trained_at": int(time.time()),
        }

    def get_metrics(self) -> dict[str, Any]:
        return dict(self._metrics)

    def predict_water_need(
        self,
        zone_id: str,
        forecast: dict[str, Any],
        growth_stage_override: str | None = None,
        store: DataStore | None = None,
    ) -> dict[str, Any]:
        ds = store or get_datastore()
        telemetry = ds.get_live_telemetry(zone_id)
        if not telemetry:
            raise ValueError(f"Unknown zone '{zone_id}'")
        zone_meta = ds.get_zone(zone_id) or {"id": zone_id, "name": zone_id, "growth_stage": "ADULT", "plant_count": 12}

        stage = (growth_stage_override or zone_meta.get("growth_stage") or "ADULT").upper()
        is_adult = 1.0 if stage == "ADULT" else 0.0
        plant_count = float(zone_meta.get("plant_count", 12))

        if telemetry.get("soil_moisture_raw") is not None:
            soil_m = raw_soil_to_moisture_percent(float(telemetry["soil_moisture_raw"]))
        else:
            soil_m = float(telemetry.get("soil_moisture", 45.0))
        air_temp = float(telemetry.get("temperature", 24.5))
        air_hum = float(telemetry.get("air_humidity", 62.0))
        tank_level = float(telemetry.get("water_tank_level", 80.0))

        # Pump flow calibration: ~75 mL/sec across zone drip manifold
        pump_flow_ml_per_sec = 75.0
        projected_moisture = soil_m
        daily_predictions: list[dict[str, Any]] = []

        for day in forecast.get("days", []):
            t_max = float(day.get("temp_max_c", 26.0))
            rain_mm = float(day.get("precipitation_mm", 0.0))
            et0_mm = float(day.get("et0_mm", 3.8))

            features = np.array(
                [[projected_moisture, air_temp, air_hum, t_max, rain_mm, et0_mm, is_adult, plant_count]]
            )
            predicted_ml = max(0.0, round(float(self._model.predict(features)[0]), 1))

            if rain_mm >= 4.0 and projected_moisture >= 42.0:
                action = "SKIP_RAIN"
                recommended_sec = 0
                projected_moisture = min(78.0, projected_moisture + rain_mm * 1.4)
            elif predicted_ml >= 950.0 or projected_moisture < 45.0:
                action = "IRRIGATE"
                recommended_sec = int(max(10, min(90, round(predicted_ml / pump_flow_ml_per_sec))))
                projected_moisture = min(68.0, projected_moisture + 12.0)
            else:
                action = "MONITOR"
                recommended_sec = int(max(0, min(30, round(predicted_ml / pump_flow_ml_per_sec))))
                projected_moisture = max(25.0, projected_moisture - 3.5)

            daily_predictions.append(
                {
                    "date": day.get("date"),
                    "predicted_ml": predicted_ml,
                    "recommended_pump_seconds": recommended_sec,
                    "rain_expected_mm": rain_mm,
                    "temp_max_c": t_max,
                    "et0_mm": et0_mm,
                    "action": action,
                }
            )

        total_ml = round(sum(d["predicted_ml"] for d in daily_predictions), 1)
        today_pred = daily_predictions[0] if daily_predictions else None

        if today_pred and tank_level < 15.0 and today_pred["action"] == "IRRIGATE":
            summary = (
                f"Low tank ({tank_level:.1f}%): refill reservoir before executing today's "
                f"{today_pred['predicted_ml']:.0f} mL irrigation."
            )
        elif today_pred and today_pred["action"] == "IRRIGATE":
            summary = (
                f"Soil moisture at {soil_m:.1f}% ({stage}, {int(plant_count)} plants). "
                f"Recommend {today_pred['predicted_ml']:.0f} mL today (~{today_pred['recommended_pump_seconds']}s pump)."
            )
        elif today_pred and today_pred["action"] == "SKIP_RAIN":
            summary = (
                f"Forecast rainfall ({today_pred['rain_expected_mm']} mm) covers crop ET0; "
                "defer pump activation."
            )
        else:
            summary = f"Soil moisture ({soil_m:.1f}%) within acceptable range; monitor next cycle."

        return {
            "zone_id": zone_id,
            "zone_name": zone_meta.get("name", zone_id),
            "growth_stage": stage,
            "plant_count": int(plant_count),
            "weather_source": forecast.get("source", "fallback"),
            "current_telemetry": telemetry,
            "total_5day_ml": total_ml,
            "today_recommended_ml": today_pred["predicted_ml"] if today_pred else 0.0,
            "today_recommended_pump_seconds": today_pred["recommended_pump_seconds"] if today_pred else 0,
            "daily_schedule": daily_predictions,
            "summary": summary,
            "model_r2": self._metrics["r2_score"],
        }


_predictor_instance: WaterNeedPredictor | None = None
_predictor_lock = threading.Lock()


def get_water_predictor() -> WaterNeedPredictor:
    """Return singleton trained WaterNeedPredictor."""
    global _predictor_instance
    if _predictor_instance is None:
        with _predictor_lock:
            if _predictor_instance is None:
                _predictor_instance = WaterNeedPredictor()
    return _predictor_instance
