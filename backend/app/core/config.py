"""Application configuration loaded from environment variables."""

import os
from functools import lru_cache
from pathlib import Path
from pydantic_settings import BaseSettings, SettingsConfigDict


_BACKEND_DIR = Path(__file__).resolve().parent.parent.parent


class Settings(BaseSettings):
    """Runtime settings for the GreenCare backend."""

    model_config = SettingsConfigDict(
        env_file=(_BACKEND_DIR / ".env", ".env"),
        env_file_encoding="utf-8",
        extra="ignore",
    )

    APP_ENV: str = "development"
    DEMO_MODE: bool = True
    FIREBASE_CREDENTIALS_PATH: str = ""
    FIREBASE_DATABASE_URL: str = ""
    GEMINI_API_KEY: str = ""
    GEMINI_MODEL: str = "gemini-2.5-flash"
    LLM_PROVIDER: str = "auto"
    LOCAL_LLM_BASE_URL: str = "http://localhost:1234/v1"
    LOCAL_LLM_MODEL: str = "google/gemma-4-e4b"
    LOCAL_LLM_API_KEY: str = "lm-studio"
    LOCAL_LLM_TIMEOUT_SECONDS: float = 45.0
    LOCAL_LLM_HISTORY_TURNS: int = 6
    LLM_CONTEXT_WINDOW_TOKENS: int = 8192
    WEATHER_API_KEY: str = ""
    GREENHOUSE_LAT: float = 35.8925
    GREENHOUSE_LON: float = 10.5809
    TELEMETRY_SIM_INTERVAL_SECONDS: int = 6
    ARCHIVER_INTERVAL_MINUTES: int = 15
    CORS_ORIGINS: str = "http://localhost:5173,http://127.0.0.1:5173"
    DEMO_ADMIN_EMAIL: str = "admin@greencare.tn"
    DEMO_ADMIN_PASSWORD: str = "GreenCare2026!"
    DEMO_TOKEN_SECRET: str = "greencare-local-dev-secret-change-me"
    LOCAL_STORE_PATH: str = "data/local_store.json"
    HISTORY_DATABASE_URL: str = ""

    @property
    def history_conninfo(self) -> str:
        if self.HISTORY_DATABASE_URL.strip():
            return self.HISTORY_DATABASE_URL.strip()
        # libpq reads the remaining PG* settings from the process environment.
        return "connect_timeout=5" if os.environ.get("PGHOST") else ""

    @property
    def resolved_firebase_credentials_path(self) -> Path | None:
        """Resolve the service account credentials path whether relative to CWD or backend directory."""
        if not self.FIREBASE_CREDENTIALS_PATH:
            return None
        p = Path(self.FIREBASE_CREDENTIALS_PATH)
        if p.is_file():
            return p
        backend_dir = Path(__file__).resolve().parent.parent.parent
        alt_p = backend_dir / self.FIREBASE_CREDENTIALS_PATH
        if alt_p.is_file():
            return alt_p
        return None

    @property
    def firebase_enabled(self) -> bool:
        """Return True only when Firebase Admin credentials and RTDB URL are active."""
        if self.DEMO_MODE:
            return False
        if not self.FIREBASE_DATABASE_URL.strip():
            return False
        return self.resolved_firebase_credentials_path is not None

    @property
    def cors_origins_list(self) -> list[str]:
        """Parse comma-separated CORS origins."""
        return [origin.strip() for origin in self.CORS_ORIGINS.split(",") if origin.strip()]


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings."""
    return Settings()
