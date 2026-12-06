"""Agronomist AI Assistant chat endpoints."""

from __future__ import annotations

import json
from collections.abc import Iterator
from typing import Any

from fastapi import APIRouter, Depends, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

from app.core.firebase import DataStore, get_datastore
from app.core.security import AuthenticatedUser, get_current_user
from app.services.llm_agent import (
    chat_with_agronomist,
    generate_conversation_suggestions,
    generate_treatment_plan,
    stream_chat_with_agronomist,
)

router = APIRouter(prefix="/assistant", tags=["assistant"])


class ChatRequest(BaseModel):
    message: str = Field(min_length=1, max_length=2000)
    zone_id: str | None = None
    conversation_id: str | None = None
    previous_suggestions: list[str] = Field(default_factory=list, max_length=30)


class TreatmentPlanRequest(BaseModel):
    disease_label: str = Field(min_length=1, max_length=200)
    confidence: float = Field(default=0.85, ge=0.0, le=1.0)
    is_healthy: bool = False
    detections: list[dict[str, Any]] = Field(default_factory=list)
    language: str = "fr"
    zone_id: str | None = None


class SuggestionsRequest(BaseModel):
    conversation_id: str | None = None
    language: str = "fr"
    messages: list[dict[str, str]] = Field(default_factory=list)
    previous_suggestions: list[str] = Field(default_factory=list, max_length=30)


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
        previous_suggestions=body.previous_suggestions,
        store=store,
    )


@router.post("/chat/stream")
def assistant_chat_stream(
    body: ChatRequest,
    user: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> StreamingResponse:
    """Stream status, thinking, tool calls, and tokens as Server-Sent Events."""

    def event_generator() -> Iterator[str]:
        for evt in stream_chat_with_agronomist(
            message=body.message,
            user_id=user.uid,
            zone_id=body.zone_id,
            conversation_id=body.conversation_id,
            previous_suggestions=body.previous_suggestions,
            store=store,
        ):
            yield f"data: {json.dumps(evt, ensure_ascii=False)}\n\n"

    return StreamingResponse(
        event_generator(),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",
        },
    )


@router.get("/conversations")
def list_user_conversations(
    user: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """List saved chat conversations for the authenticated user."""
    convs = store.list_conversations(user.uid)
    return {
        "count": len(convs),
        "items": [
            {key: value for key, value in conv.items() if key not in {"context_summary", "suggestion_history"}}
            for conv in convs
        ],
    }


@router.get("/conversations/{conv_id}")
def get_user_conversation(
    conv_id: str,
    user: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Fetch a single saved chat conversation for the authenticated user."""
    conv = store.get_conversation(conv_id, user.uid)
    if not conv:
        raise HTTPException(status_code=404, detail=f"Conversation '{conv_id}' not found")
    return {
        key: value
        for key, value in conv.items()
        if key not in {"context_summary", "suggestion_history"}
    }


@router.delete("/conversations/{conv_id}")
def delete_user_conversation(
    conv_id: str,
    user: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Delete a saved chat conversation for the authenticated user."""
    deleted = store.delete_conversation(conv_id, user.uid)
    if not deleted:
        raise HTTPException(status_code=404, detail=f"Conversation '{conv_id}' not found")
    return {"deleted": True, "id": conv_id}


@router.post("/treatment-plan")
def assistant_treatment_plan(
    body: TreatmentPlanRequest,
    _: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Generate an LLM-backed agronomic treatment plan for a leaf scan."""
    return generate_treatment_plan(
        disease_label=body.disease_label,
        confidence=body.confidence,
        is_healthy=body.is_healthy,
        detections=body.detections,
        language=body.language,
        zone_id=body.zone_id,
        store=store,
    )


@router.post("/suggestions")
def assistant_suggestions(
    body: SuggestionsRequest,
    user: AuthenticatedUser = Depends(get_current_user),
    store: DataStore = Depends(get_datastore),
) -> dict[str, Any]:
    """Generate dynamic suggestions for a new or existing conversation."""
    return generate_conversation_suggestions(
        user_id=user.uid,
        conversation_id=body.conversation_id,
        language=body.language,
        messages=body.messages,
        previous_suggestions=body.previous_suggestions,
        store=store,
    )
