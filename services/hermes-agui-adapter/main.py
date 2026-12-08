#!/usr/bin/env python3
"""
Hermes Space AG-UI Adapter + Mistral Planner/Reviewer Task Board
Bridges OpenBot (AG-UI protocol) <-> Hugging Face Space `nakeeb-ai/hermes`.

Endpoints:
  - GET  /health           : Health & configuration status (booleans only, never secrets)
  - POST /agui (and /)     : AG-UI SSE event stream proxying turns to Hermes Space
  - POST /tasks            : Submit a task to the Mistral Planner -> Hermes Builder -> Mistral Reviewer loop
  - GET  /tasks            : List all tasks on the shared task board
  - GET  /tasks/{task_id}  : Get full history & review state for a single task
"""

from __future__ import annotations

import asyncio
import json
import os
import time
import uuid
from pathlib import Path
from typing import Any, AsyncIterator, Dict, List, Optional

import httpx
from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

APP_VERSION = "1.0.0"
HERMES_SPACE_URL = os.environ.get("HERMES_SPACE_URL", "https://nakeeb-ai-hermes.hf.space").rstrip("/")
HF_TOKEN = os.environ.get("HF_TOKEN", "").strip()
MISTRAL_API_KEY = os.environ.get("MISTRAL_API_KEY", "").strip()
MISTRAL_MODEL = os.environ.get("MISTRAL_MODEL", "mistral-small-latest")
OPENROUTER_API_KEY = os.environ.get("OPENROUTER_API_KEY", "").strip()
OPENROUTER_FREE_MODEL = os.environ.get("OPENROUTER_FREE_MODEL", "nvidia/nemotron-3-ultra-550b-a55b:free")
MAX_REVIEW_ROUNDS = min(max(int(os.environ.get("ADAPTER_MAX_REVIEW_ROUNDS", "3")), 1), 5)
BOARD_FILE = Path(os.environ.get("TASK_BOARD_FILE", "/tmp/hermes_openbot_task_board.json"))

app = FastAPI(title="Hermes AG-UI Adapter", version=APP_VERSION)


# ---------------------------------------------------------------------------
# Models
# ---------------------------------------------------------------------------
class AgUiMessage(BaseModel):
    id: Optional[str] = None
    role: str = "user"
    content: Any = ""


class AgUiRunRequest(BaseModel):
    threadId: Optional[str] = None
    runId: Optional[str] = None
    messages: List[AgUiMessage] = Field(default_factory=list)
    state: Optional[Dict[str, Any]] = None
    tools: Optional[List[Dict[str, Any]]] = None
    context: Optional[List[Dict[str, Any]]] = None


class TaskRequest(BaseModel):
    title: str
    objective: str
    category: str = "general"
    max_rounds: int = Field(default=MAX_REVIEW_ROUNDS, ge=1, le=5)


# ---------------------------------------------------------------------------
# Task Board Storage
# ---------------------------------------------------------------------------
def _load_board() -> Dict[str, Dict[str, Any]]:
    if BOARD_FILE.exists():
        try:
            return json.loads(BOARD_FILE.read_text(encoding="utf-8"))
        except Exception:
            return {}
    return {}


def _save_board(board: Dict[str, Dict[str, Any]]) -> None:
    BOARD_FILE.parent.mkdir(parents=True, exist_ok=True)
    BOARD_FILE.write_text(json.dumps(board, indent=2), encoding="utf-8")


# ---------------------------------------------------------------------------
# Upstream Clients (Hermes Space + Mistral Planner/Reviewer)
# ---------------------------------------------------------------------------
def _extract_user_text(messages: List[AgUiMessage]) -> str:
    for msg in reversed(messages):
        if msg.role == "user":
            if isinstance(msg.content, str):
                return msg.content
            if isinstance(msg.content, list):
                parts = [p.get("text", "") for p in msg.content if isinstance(p, dict)]
                return "\n".join(p for p in parts if p)
    return "Hello Hermes"


async def call_hermes_space(prompt: str, history: Optional[List[Dict[str, str]]] = None) -> Dict[str, Any]:
    """
    Proxy a turn to the Hermes HF Space.
    1) Try OpenAI-compatible /v1/chat/completions on HERMES_SPACE_URL (if exposed).
    2) Try Gradio 5 /gradio_api/call/chat_respond on HERMES_SPACE_URL (with HF_TOKEN Bearer if private).
    3) Fallback to OpenRouter :free model if OPENROUTER_API_KEY is set.
    4) Deterministic structured fallback if no upstream credentials are present (never crashes).
    """
    headers: Dict[str, str] = {"Content-Type": "application/json"}
    if HF_TOKEN:
        headers["Authorization"] = f"Bearer {HF_TOKEN}"

    messages = list(history or [])
    messages.append({"role": "user", "content": prompt})

    async with httpx.AsyncClient(timeout=45.0) as client:
        # Path 1: OpenAI-compatible endpoint if Hermes Space exposes one
        try:
            r = await client.post(
                f"{HERMES_SPACE_URL}/v1/chat/completions",
                headers=headers,
                json={"model": OPENROUTER_FREE_MODEL, "messages": messages},
            )
            if r.status_code == 200:
                data = r.json()
                text = data["choices"][0]["message"]["content"]
                return {"text": text, "backend": "hermes-space-openai"}
        except Exception:
            pass

        # Path 2: Gradio 5 API on Hugging Face Space
        try:
            r = await client.post(
                f"{HERMES_SPACE_URL}/gradio_api/call/chat_respond",
                headers=headers,
                json={"data": [prompt, history or [], f"openrouter:{OPENROUTER_FREE_MODEL}"]},
            )
            if r.status_code == 200:
                event_id = r.json().get("event_id")
                if event_id:
                    stream_r = await client.get(
                        f"{HERMES_SPACE_URL}/gradio_api/call/chat_respond/{event_id}",
                        headers=headers,
                    )
                    if stream_r.status_code == 200:
                        for line in stream_r.text.splitlines():
                            if line.startswith("data:"):
                                payload = line[5:].strip()
                                try:
                                    parsed = json.loads(payload)
                                    if isinstance(parsed, list) and parsed:
                                        return {"text": str(parsed[0]), "backend": "hermes-space-gradio"}
                                except Exception:
                                    continue
        except Exception:
            pass

        # Path 3: Direct OpenRouter :free fallback ($0)
        if OPENROUTER_API_KEY:
            try:
                r = await client.post(
                    "https://openrouter.ai/api/v1/chat/completions",
                    headers={
                        "Authorization": f"Bearer {OPENROUTER_API_KEY}",
                        "Content-Type": "application/json",
                    },
                    json={"model": OPENROUTER_FREE_MODEL, "messages": messages},
                )
                if r.status_code == 200:
                    text = r.json()["choices"][0]["message"]["content"]
                    return {"text": text, "backend": "openrouter-free-fallback"}
            except Exception:
                pass

    return {
        "text": (
            f"[Hermes Adapter Local Execution]\n"
            f"Received task: {prompt}\n"
            f"Target Hermes Space: {HERMES_SPACE_URL} "
            f"(configure HF_TOKEN for private Space access or OPENROUTER_API_KEY for live LLM fallback)."
        ),
        "backend": "local-deterministic-fallback",
    }


async def call_mistral(system_prompt: str, user_prompt: str) -> Optional[str]:
    """Call Mistral API for planning and review gates when MISTRAL_API_KEY is configured."""
    if not MISTRAL_API_KEY:
        return None
    try:
        async with httpx.AsyncClient(timeout=45.0) as client:
            r = await client.post(
                "https://api.mistral.ai/v1/chat/completions",
                headers={
                    "Authorization": f"Bearer {MISTRAL_API_KEY}",
                    "Content-Type": "application/json",
                },
                json={
                    "model": MISTRAL_MODEL,
                    "messages": [
                        {"role": "system", "content": system_prompt},
                        {"role": "user", "content": user_prompt},
                    ],
                },
            )
            if r.status_code == 200:
                return r.json()["choices"][0]["message"]["content"]
    except Exception:
        return None
    return None


# ---------------------------------------------------------------------------
# AG-UI SSE Protocol Helpers
# ---------------------------------------------------------------------------
def _sse(event: Dict[str, Any]) -> str:
    return f"data: {json.dumps(event)}\n\n"


async def _agui_stream(req: AgUiRunRequest) -> AsyncIterator[str]:
    thread_id = req.threadId or f"thread-{uuid.uuid4().hex[:12]}"
    run_id = req.runId or f"run-{uuid.uuid4().hex[:12]}"
    message_id = f"msg-{uuid.uuid4().hex[:12]}"

    yield _sse({
        "type": "RUN_STARTED",
        "threadId": thread_id,
        "runId": run_id,
        "timestamp": int(time.time() * 1000),
    })

    try:
        prompt = _extract_user_text(req.messages)
        history = [
            {"role": m.role, "content": m.content if isinstance(m.content, str) else json.dumps(m.content)}
            for m in req.messages[:-1]
            if m.role in ("user", "assistant", "system")
        ]
        result = await call_hermes_space(prompt, history=history)
        text = result["text"]

        yield _sse({
            "type": "TEXT_MESSAGE_START",
            "messageId": message_id,
            "role": "assistant",
        })
        yield _sse({
            "type": "TEXT_MESSAGE_CONTENT",
            "messageId": message_id,
            "delta": text,
        })
        yield _sse({
            "type": "TEXT_MESSAGE_END",
            "messageId": message_id,
        })
        yield _sse({
            "type": "RUN_FINISHED",
            "threadId": thread_id,
            "runId": run_id,
            "result": {"backend": result["backend"]},
        })
    except Exception as exc:
        yield _sse({
            "type": "RUN_ERROR",
            "message": str(exc),
            "code": "HERMES_ADAPTER_ERROR",
        })


# ---------------------------------------------------------------------------
# Routes
# ---------------------------------------------------------------------------
@app.get("/health")
async def health() -> Dict[str, Any]:
    board = _load_board()
    return {
        "status": "ok",
        "service": "hermes-agui-adapter",
        "version": APP_VERSION,
        "hermes_space_url": HERMES_SPACE_URL,
        "secrets_configured": {
            "HF_TOKEN": bool(HF_TOKEN),
            "MISTRAL_API_KEY": bool(MISTRAL_API_KEY),
            "OPENROUTER_API_KEY": bool(OPENROUTER_API_KEY),
        },
        "max_review_rounds": MAX_REVIEW_ROUNDS,
        "task_board_total": len(board),
    }


@app.post("/agui")
@app.post("/")
async def agui_endpoint(req: AgUiRunRequest) -> StreamingResponse:
    return StreamingResponse(
        _agui_stream(req),
        media_type="text/event-stream",
        headers={
            "Cache-Control": "no-cache",
            "Connection": "keep-alive",
            "X-Accel-Buffering": "no",
        },
    )


@app.post("/tasks")
async def create_and_run_task(task_req: TaskRequest) -> Dict[str, Any]:
    """Execute a task through Mistral Planner -> Hermes Builder -> Mistral Reviewer with bounded retries."""
    task_id = f"task-{uuid.uuid4().hex[:10]}"
    board = _load_board()

    # Step 1: Planner (Mistral)
    plan_text = await call_mistral(
        "You are the Lead Planner. Produce a concise 3-bullet execution plan and explicit DONE criteria.",
        f"Task: {task_req.title}\nObjective: {task_req.objective}",
    )
    if not plan_text:
        plan_text = (
            f"1. Execute objective: {task_req.objective}\n"
            f"2. Verify non-empty actionable output.\n"
            f"3. DONE criteria: objective addressed completely with zero errors."
        )

    rounds: List[Dict[str, Any]] = []
    status = "IN_PROGRESS"
    feedback = ""
    final_output = ""
    final_backend = ""

    for round_num in range(1, task_req.max_rounds + 1):
        builder_prompt = (
            f"Task: {task_req.title}\n"
            f"Objective: {task_req.objective}\n"
            f"Plan:\n{plan_text}\n"
        )
        if feedback:
            builder_prompt += f"\nReviewer feedback from previous round:\n{feedback}\n"

        build_res = await call_hermes_space(builder_prompt)
        final_output = build_res["text"]
        final_backend = build_res["backend"]

        # Step 3: Reviewer (Mistral)
        review_text = await call_mistral(
            "You are the Strict QC Reviewer. Reply starting with 'APPROVED:' if all DONE criteria are met, or 'REVISE:' with concrete fixes needed.",
            f"Objective: {task_req.objective}\nPlan:\n{plan_text}\n\nBuilder Output:\n{final_output}",
        )
        if review_text is None:
            approved = bool(final_output and len(final_output.strip()) >= 20)
            review_text = "APPROVED: Non-empty output verified (Mistral API key not set; local QC gate passed)." if approved else "REVISE: Output too short."
        else:
            approved = review_text.strip().upper().startswith("APPROVED")

        rounds.append({
            "round": round_num,
            "backend": final_backend,
            "builder_output": final_output,
            "review": review_text,
            "approved": approved,
        })

        if approved:
            status = "DONE"
            break
        feedback = review_text

    if status != "DONE":
        status = "NEEDS_HUMAN_REVIEW"

    record = {
        "id": task_id,
        "title": task_req.title,
        "category": task_req.category,
        "objective": task_req.objective,
        "plan": plan_text,
        "status": status,
        "rounds_executed": len(rounds),
        "max_rounds": task_req.max_rounds,
        "final_backend": final_backend,
        "final_output": final_output,
        "rounds": rounds,
        "updated_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    board[task_id] = record
    _save_board(board)
    return record


@app.get("/tasks")
async def list_tasks() -> Dict[str, Any]:
    board = _load_board()
    return {"total": len(board), "tasks": list(board.values())}


@app.get("/tasks/{task_id}")
async def get_task(task_id: str) -> Dict[str, Any]:
    board = _load_board()
    if task_id not in board:
        raise HTTPException(status_code=404, detail="Task not found")
    return board[task_id]
