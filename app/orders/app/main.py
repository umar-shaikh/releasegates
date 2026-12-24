from __future__ import annotations

import asyncio
import os
import random
import secrets
import time
from typing import Any

import httpx
from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

SERVICE_NAME = os.getenv("SERVICE_NAME", "orders")
SERVICE_VERSION = os.getenv("SERVICE_VERSION", "v1")
CATALOG_URL = os.getenv(
    "CATALOG_URL", "http://catalog.releasegates.svc.cluster.local:8080"
)
FAULT_RATE = max(0.0, min(1.0, float(os.getenv("FAULT_RATE", "0"))))
FAULT_LATENCY_MS = max(0, int(os.getenv("FAULT_LATENCY_MS", "0")))
START_TIME = time.time()

REQUEST_COUNT = Counter(
    "http_requests_total",
    "Total HTTP requests handled by ReleaseGates services",
    ["service", "version", "method", "path", "status"],
)
REQUEST_LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency in seconds",
    ["service", "version", "method", "path"],
)

app = FastAPI(title="ReleaseGates Orders", version=SERVICE_VERSION)


async def maybe_inject_fault() -> None:
    """Simulate a bad release or slow dependency for the progressive-delivery demo."""
    if FAULT_LATENCY_MS:
        await asyncio.sleep(FAULT_LATENCY_MS / 1000)
    if FAULT_RATE > 0 and random.random() < FAULT_RATE:
        raise HTTPException(status_code=503, detail="injected orders fault")


async def fetch_catalog() -> list[dict[str, Any]]:
    async with httpx.AsyncClient(timeout=2.0) as client:
        response = await client.get(f"{CATALOG_URL}/api/catalog")
        response.raise_for_status()
        payload = response.json()
        items = payload.get("items", [])
        return items if isinstance(items, list) else []


@app.middleware("http")
async def record_metrics(request: Request, call_next):
    if request.url.path in {"/metrics", "/healthz", "/readyz"}:
        return await call_next(request)

    started = time.perf_counter()
    status = 500
    try:
        response = await call_next(request)
        status = response.status_code
        return response
    finally:
        elapsed = time.perf_counter() - started
        labels = {
            "service": SERVICE_NAME,
            "version": SERVICE_VERSION,
            "method": request.method,
            "path": request.url.path,
        }
        REQUEST_COUNT.labels(status=str(status), **labels).inc()
        REQUEST_LATENCY.labels(**labels).observe(elapsed)


@app.get("/")
async def root() -> dict[str, Any]:
    return {"service": SERVICE_NAME, "version": SERVICE_VERSION, "status": "ok"}


@app.get("/healthz")
async def healthz() -> dict[str, Any]:
    return {"status": "ok", "service": SERVICE_NAME, "version": SERVICE_VERSION}


@app.get("/readyz")
async def readyz() -> dict[str, Any]:
    return {"status": "ready", "service": SERVICE_NAME, "version": SERVICE_VERSION}


@app.get("/metrics")
async def metrics() -> Response:
    return Response(content=generate_latest(), media_type=CONTENT_TYPE_LATEST)


@app.get("/api/orders")
async def create_order() -> dict[str, Any]:
    await maybe_inject_fault()
    try:
        items = await fetch_catalog()
    except (httpx.HTTPError, ValueError) as exc:
        raise HTTPException(status_code=502, detail="catalog dependency unavailable") from exc

    selected = items[:1]
    return {
        "service": SERVICE_NAME,
        "version": SERVICE_VERSION,
        "order_id": f"ord-{secrets.token_hex(4)}",
        "items": selected,
        "uptime_seconds": round(time.time() - START_TIME, 3),
    }
