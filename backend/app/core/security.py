"""Authentication and Role-Based Access Control (RBAC) dependencies."""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import logging
import time
from typing import Any

from fastapi import Depends, HTTPException, Query, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel

from app.core.config import Settings, get_settings
from app.core.firebase import DataStore, fb_auth, get_datastore

logger = logging.getLogger(__name__)
bearer_scheme = HTTPBearer(auto_error=False)


class AuthenticatedUser(BaseModel):
    """Represents the verified caller attached to a FastAPI request."""

    uid: str
    email: str
    name: str
    role: str = "user"
    status: str = "active"


def issue_demo_token(user: dict[str, Any], settings: Settings | None = None, ttl_seconds: int = 86400) -> str:
    """Create an HMAC-SHA256 signed bearer token for local simulator mode."""
    cfg = settings or get_settings()
    payload = {
        "uid": user["uid"],
        "email": user["email"],
        "role": user.get("role", "user"),
        "exp": int(time.time()) + ttl_seconds,
    }
    raw_payload = base64.urlsafe_b64encode(json.dumps(payload, separators=(",", ":")).encode("utf-8")).decode("ascii")
    sig = hmac.new(cfg.DEMO_TOKEN_SECRET.encode("utf-8"), raw_payload.encode("utf-8"), hashlib.sha256).hexdigest()
    return f"gc_demo.{raw_payload}.{sig}"


def verify_demo_token(token: str, settings: Settings | None = None) -> dict[str, Any] | None:
    """Verify an HMAC-SHA256 demo token and return its payload if valid."""
    cfg = settings or get_settings()
    parts = token.split(".")
    if len(parts) != 3 or parts[0] != "gc_demo":
        return None
    _, raw_payload, sig = parts
    expected_sig = hmac.new(
        cfg.DEMO_TOKEN_SECRET.encode("utf-8"), raw_payload.encode("utf-8"), hashlib.sha256
    ).hexdigest()
    if not hmac.compare_digest(sig, expected_sig):
        return None
    try:
        padded = raw_payload + "=" * (-len(raw_payload) % 4)
        payload = json.loads(base64.urlsafe_b64decode(padded.encode("ascii")).decode("utf-8"))
    except Exception:
        return None
    if int(payload.get("exp", 0)) < int(time.time()):
        return None
    return payload


def authenticate_token(token: str, store: DataStore, settings: Settings) -> AuthenticatedUser:
    """Validate either a Firebase ID token or a local demo token."""
    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing authentication token",
            headers={"WWW-Authenticate": "Bearer"},
        )

    if settings.firebase_enabled:
        if fb_auth is None:  # pragma: no cover
            raise HTTPException(status_code=500, detail="Firebase Auth module unavailable")
        try:
            decoded = fb_auth.verify_id_token(token, clock_skew_seconds=10)
            logger.info("Firebase ID token verified successfully for UID: %s (%s)", decoded.get("uid"), decoded.get("email", "n/a"))
        except Exception as exc:
            logger.warning("Firebase ID token verification failed: %s", exc)
            raise HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail=f"Invalid Firebase ID token: {exc}",
                headers={"WWW-Authenticate": "Bearer"},
            ) from exc
        uid = decoded["uid"]
        user_doc = store.get_user(uid)
        if user_doc is None and decoded.get("email"):
            user_doc = store.get_user_by_email(str(decoded["email"]))
        default_role = (
            "admin"
            if str(decoded.get("email") or "").strip().lower() == settings.DEMO_ADMIN_EMAIL.strip().lower()
            else "user"
        )
        role = (user_doc or {}).get("role") or decoded.get("role") or default_role
        user_status = (user_doc or {}).get("status", "active")
        if user_status == "suspended":
            logger.warning("Access denied for suspended user UID: %s", uid)
            raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Account is suspended")
        return AuthenticatedUser(
            uid=uid,
            email=(user_doc or {}).get("email") or decoded.get("email", ""),
            name=(user_doc or {}).get("name") or decoded.get("name", "User"),
            role=role,
            status=user_status,
        )

    payload = verify_demo_token(token, settings=settings)
    if not payload:
        logger.warning("Demo token verification failed")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired bearer token",
            headers={"WWW-Authenticate": "Bearer"},
        )
    user_doc = store.get_user(payload["uid"])
    if not user_doc:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="User account no longer exists")
    if user_doc.get("status") == "suspended":
        logger.warning("Access denied for suspended demo user UID: %s", payload["uid"])
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Account is suspended")
    
    logger.info("Demo token verified successfully for user: %s", user_doc["email"])
    return AuthenticatedUser(
        uid=user_doc["uid"],
        email=user_doc["email"],
        name=user_doc["name"],
        role=user_doc.get("role", "user"),
        status=user_doc.get("status", "active"),
    )


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    token: str | None = Query(default=None, include_in_schema=False),
    store: DataStore = Depends(get_datastore),
    settings: Settings = Depends(get_settings),
) -> AuthenticatedUser:
    """Resolve authenticated user from Authorization header or query token (for SSE)."""
    raw_token = credentials.credentials if credentials else (token or "")
    return authenticate_token(raw_token, store=store, settings=settings)


def require_admin(user: AuthenticatedUser = Depends(get_current_user)) -> AuthenticatedUser:
    """Enforce admin role for protected management endpoints."""
    if user.role != "admin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Administrator role required",
        )
    return user
