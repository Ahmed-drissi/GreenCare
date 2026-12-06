"""FastAPI application entrypoint with APScheduler background jobs."""

from __future__ import annotations

from contextlib import asynccontextmanager
from typing import Any

from apscheduler.schedulers.background import BackgroundScheduler
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.v1 import admin, assistant, ml, telemetry
from app.core.config import get_settings
from app.core.firebase import get_datastore
from app.services.ml_predictor import get_water_predictor
from app.tasks.archiver import archive_telemetry_snapshot
from app.tasks.telemetry_simulator import simulate_telemetry_step


@asynccontextmanager
async def lifespan(app: FastAPI):
    settings = get_settings()
    store = get_datastore()
    get_water_predictor()

    scheduler = BackgroundScheduler(timezone="UTC")
    scheduler.add_job(
        simulate_telemetry_step,
        trigger="interval",
        seconds=max(5, settings.TELEMETRY_SIM_INTERVAL_SECONDS),
        id="telemetry_simulator",
        replace_existing=True,
        max_instances=1,
    )
    scheduler.add_job(
        archive_telemetry_snapshot,
        trigger="interval",
        minutes=max(1, settings.ARCHIVER_INTERVAL_MINUTES),
        id="telemetry_archiver",
        replace_existing=True,
        max_instances=1,
    )
    scheduler.start()
    app.state.scheduler = scheduler
    app.state.datastore = store
    try:
        yield
    finally:
        scheduler.shutdown(wait=False)


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title="GreenCare Smart Greenhouse API",
        version="1.0.0",
        description="FastAPI backend for GreenCare telemetry simulation, AI agronomist, ML water prediction, and admin RBAC.",
        lifespan=lifespan,
    )

    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins_list,
        allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
        allow_credentials=True,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    app.include_router(admin.router, prefix="/api/v1")
    app.include_router(telemetry.router, prefix="/api/v1")
    app.include_router(assistant.router, prefix="/api/v1")
    app.include_router(ml.router, prefix="/api/v1")

    @app.get("/health", tags=["system"])
    def health() -> dict[str, Any]:
        store = get_datastore()
        scheduler = getattr(app.state, "scheduler", None)
        return {
            "status": "ok",
            "mode": store.mode,
            "history_storage": store.history_storage,
            "firebase_enabled": settings.firebase_enabled,
            "gemini_enabled": bool(settings.GEMINI_API_KEY),
            "scheduler_running": bool(scheduler and scheduler.running),
            "zone_count": len(store.list_zones()),
        }

    return app


app = create_app()
