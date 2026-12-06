"""Admin & User Management endpoints."""

from __future__ import annotations

from typing import Any, Literal

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.core.config import Settings, get_settings
from app.core.firebase import DataStore, get_datastore
from app.core.security import AuthenticatedUser, get_current_user, issue_demo_token, require_admin

router = APIRouter(prefix="/admin", tags=["admin"])


class DemoLoginRequest(BaseModel):
    email: str
    password: str


class CreateUserRequest(BaseModel):
    email: str = Field(min_length=3)
    password: str = Field(min_length=6)
    name: str = Field(min_length=1, max_length=120)
    role: Literal["admin", "user"] = "user"


class UpdateUserRequest(BaseModel):
    role: Literal["admin", "user"] | None = None
    status: Literal["active", "suspended"] | None = None
    name: str | None = Field(default=None, min_length=1, max_length=120)


class UpsertZoneRequest(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    description: str = Field(default="", max_length=500)
    species: str | None = Field(default=None, max_length=120)
    plant_count: int | None = Field(default=None, ge=1, le=5000)
    growth_stage: Literal["CHILD", "ADULT"] | None = None
    is_active: bool | None = None


class GeneratePlantsRequest(BaseModel):
    use_llm: bool = False
    plant_type: str | None = Field(default=None, max_length=120)


@router.post("/demo-login")
def demo_login(
    body: DemoLoginRequest,
    store: DataStore = Depends(get_datastore),
    settings: Settings = Depends(get_settings),
) -> dict[str, Any]:
    """Authenticate against the local user store when Firebase Auth is not configured."""
    if settings.firebase_enabled:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Demo login is disabled when Firebase Authentication is enabled",
        )
    user = store.authenticate_local_user(body.email, body.password)
    if not user:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid email or password")
    if user.get("status") == "suspended":
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Account is suspended")
    token = issue_demo_token(user, settings=settings)
    return {"access_token": token, "token_type": "bearer", "user": user}


@router.get("/me")
def get_current_profile(user: AuthenticatedUser = Depends(get_current_user)) -> dict[str, Any]:
    """Return the authenticated caller's profile and RBAC role."""
    return user.model_dump()


@router.get("/users")
def list_users(
    _: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """List all GreenCare users (Admin only)."""
    users = store.list_users()
    return {"count": len(users), "items": users}


@router.post("/users", status_code=status.HTTP_201_CREATED)
def create_user(
    body: CreateUserRequest,
    _: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Create a new user in Firebase Auth + Firestore (Admin only)."""
    try:
        user = store.create_user(
            email=body.email,
            password=body.password,
            name=body.name,
            role=body.role,
        )
    except ValueError as exc:
        raise HTTPException(status_code=status.HTTP_409_CONFLICT, detail=str(exc)) from exc
    return {"user": user}


@router.patch("/users/{uid}")
def update_user(
    uid: str,
    body: UpdateUserRequest,
    admin_user: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Update a user's role, suspension status, or display name (Admin only)."""
    if uid == admin_user.uid and body.status == "suspended":
        raise HTTPException(status_code=400, detail="Cannot suspend your own active admin account")
    updated = store.update_user(uid, role=body.role, status=body.status, name=body.name)
    if not updated:
        raise HTTPException(status_code=404, detail=f"User '{uid}' not found")
    return {"user": updated}


@router.delete("/users/{uid}")
def delete_user(
    uid: str,
    admin_user: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Delete a user account (Admin only)."""
    if uid == admin_user.uid:
        raise HTTPException(status_code=400, detail="Cannot delete your own active admin account")
    deleted = store.delete_user(uid)
    if not deleted:
        raise HTTPException(status_code=404, detail=f"User '{uid}' not found")
    return {"deleted": True, "uid": uid}


@router.put("/zones/{zone_id}")
def upsert_zone(
    zone_id: str,
    body: UpsertZoneRequest,
    _: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Create or update a greenhouse zone and persist plant type & count (Admin only)."""
    zone = store.upsert_zone(
        zone_id=zone_id,
        name=body.name.strip(),
        description=body.description.strip(),
        species=body.species.strip() if body.species else None,
        plant_count=body.plant_count,
        growth_stage=body.growth_stage,
        is_active=body.is_active,
    )
    return {"zone": zone}


@router.post("/plants/generate")
def generate_plant_profiles_endpoint(
    body: GeneratePlantsRequest,
    _: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Generate child/adult agronomic plant profiles from JK-TK/PlantDiseaseDetection and save to DB."""
    items = store.regenerate_plant_profiles(
        use_llm=body.use_llm,
        plant_type=body.plant_type,
    )
    return {"count": len(items), "items": items}


@router.delete("/zones/{zone_id}")
def delete_zone(
    zone_id: str,
    _: AuthenticatedUser = Depends(require_admin),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Delete a greenhouse zone from Firestore and RTDB live state (Admin only)."""
    store.delete_zone(zone_id)
    return {"deleted": True, "zone_id": zone_id}
