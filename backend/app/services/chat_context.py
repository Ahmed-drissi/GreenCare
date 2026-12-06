"""Bound the model's conversation context without trimming the saved transcript."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from typing import Any


def estimate_tokens(text: str) -> int:
    # Leave headroom for tokenizers that split multilingual text more aggressively.
    return (len(text.encode("utf-8")) + 2) // 3


def conversation_messages(records: list[dict[str, Any]]) -> list[dict[str, str]]:
    messages = []
    for record in records:
        role = str(record.get("sender") or record.get("role") or "").lower()
        text = str(record.get("text") or record.get("content") or "").strip()
        if role in {"user", "assistant"} and text:
            messages.append({"role": role, "content": text})
    return messages


@dataclass
class ChatContext:
    recent: list[dict[str, str]] = field(default_factory=list)
    summary: str = ""
    checkpoint: dict[str, Any] | None = None


def _clip(text: str, budget: int) -> str:
    if estimate_tokens(text) <= budget:
        return text
    if budget <= 4:
        return ""
    data = text.encode("utf-8")
    half = (budget * 3 - 5) // 2
    return data[:half].decode("utf-8", "ignore") + " … " + data[-half:].decode("utf-8", "ignore")


def compact_history(
    messages: list[dict[str, str]],
    checkpoint: dict[str, Any],
    budget: int,
    recent_turns: int,
    batch_limit: int,
    summarize: Callable[[str, str], str],
) -> ChatContext:
    """Summarize the past in bounded batches and keep the newest turns verbatim."""
    covered = checkpoint.get("covered_messages", 0)
    summary = checkpoint.get("summary", "")
    if not isinstance(covered, int) or not isinstance(summary, str) or not (0 < covered <= len(messages)):
        covered, summary = 0, ""
    if not summary:
        covered = 0

    sizes = [estimate_tokens(item["content"]) + 8 for item in messages]
    if sum(sizes[covered:]) + estimate_tokens(summary) <= budget:
        return ChatContext(messages[covered:], summary)

    tail = len(messages)
    tail_size = 0
    for index in range(tail - 1, max(covered, tail - max(1, recent_turns) * 2) - 1, -1):
        if tail_size + sizes[index] > budget * 2 // 3:
            break
        tail = index
        tail_size += sizes[index]
    if tail < len(messages) and messages[tail]["role"] == "assistant":
        tail_size -= sizes[tail]
        tail += 1
    summary_budget = min(520, budget - tail_size)
    if summary_budget <= 4:
        return ChatContext(messages[tail:])

    # The summarizer runs separately from chat, with its own bounded input.
    part_size = min(2000, (batch_limit - 8) * 3 // 4)
    batch: list[str] = []
    batch_size = 0
    generated = True
    for message in messages[covered:tail]:
        text = f'{message["role"]}: {message["content"]}'
        # Slice characters before sending a huge individual message to the model.
        for start in range(0, len(text), part_size):
            part = text[start : start + part_size]
            cost = estimate_tokens(part) + 1
            if batch and batch_size + cost > batch_limit:
                transcript = "\n".join(batch)
                result = summarize(summary, transcript)
                generated = generated and bool(result)
                summary = _clip(result or f"{summary}\n{transcript}", summary_budget)
                batch, batch_size = [], 0
            batch.append(part)
            batch_size += cost
    if batch:
        transcript = "\n".join(batch)
        result = summarize(summary, transcript)
        generated = generated and bool(result)
        summary = result or f"{summary}\n{transcript}"

    summary = _clip(summary, summary_budget)
    saved = {"summary": summary, "covered_messages": tail} if generated and tail > covered else None
    return ChatContext(messages[tail:], summary, saved)
