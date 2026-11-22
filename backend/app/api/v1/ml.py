"""Predictive Water-Need ML endpoints."""

from __future__ import annotations

from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from app.core.firebase import DataStore, get_datastore
from app.core.security import AuthenticatedUser, get_current_user
from app.services.llm_agent import trigger_irrigation
from app.services.ml_predictor import get_water_predictor
from app.services.weather_service import fetch_5day_forecast

router = APIRouter(prefix="/ml", tags=["ml"])


class WaterPredictionRequest(BaseModel):
    zone_id: str = "zone_1"
    growth_stage: Literal["CHILD", "ADULT"] | None = None
    execute_now: bool = False


@router.post("/predict-water-need")
async def predict_water_need_endpoint(
    body: WaterPredictionRequest,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Predict 5-day irrigation requirements using weather forecast + live RTDB state."""
    forecast = await fetch_5day_forecast()
    predictor = get_water_predictor()
    try:
        prediction = predictor.predict_water_need(
            zone_id=body.zone_id,
            forecast=forecast,
            growth_stage_override=body.growth_stage,
            store=store,
        )
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc

    execution_result = None
    if body.execute_now and prediction["today_recommended_pump_seconds"] > 0:
        execution_result = trigger_irrigation(
            store,
            zone_id=body.zone_id,
            duration_seconds=prediction["today_recommended_pump_seconds"],
        )

    prediction["execution_result"] = execution_result
    return prediction


@router.get("/metrics")
def get_ml_metrics(
    _: AuthenticatedUser = Depends(get_current_user),
) -> dict[str, Any]:
    """Return validation metrics and feature importances for the water-need ML model."""
    return get_water_predictor().get_metrics()
