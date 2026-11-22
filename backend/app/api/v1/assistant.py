"""Agronomist AI Assistant chat endpoints."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

from app.core.firebase import DataStore, get_datastore
from app.core.security import AuthenticatedUser, get_current_user
from app.services.llm_agent import chat_with_agronomist

router = APIRouter(prefix="/assistant", tags=["assistant"])


class ChatRequest(BaseModel):
    message: str = Field(min_length=1, max_length=2000)
    zone_id: str = "zone_1"
    conversation_id: str | None = None


@router.post("/chat")
def assistant_chat(
    body: ChatRequest,
    user: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Chat with the GreenCare AI Agronomist with live telemetry & actuator tool calling."""
    return chat_with_agronomist(
        message=body.message,
        user_id=user.uid,
        zone_id=body.zone_id,
        conversation_id=body.conversation_id,
        store=store,
    )


@router.get("/conversations")
def list_user_conversations(
    user: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """List saved chat conversations for the authenticated user."""
    convs = store.list_conversations(user.uid)
    return {"count": len(convs), "items": convs}
