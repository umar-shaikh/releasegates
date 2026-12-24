from __future__ import annotations

import asyncio
import os
import random
import time
from typing import Any

from fastapi import FastAPI, HTTPException, Request, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest

SERVICE_NAME = os.getenv("SERVICE_NAME", "catalog")
SERVICE_VERSION = os.getenv("SERVICE_VERSION", "v1")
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

ITEMS: list[dict[str, Any]] = [
    {"sku": "sku-1001", "name": "ReleaseGate Mug", "price": 12.5},
    {"sku": "sku-1002", "name": "Canary Sticker Pack", "price": 4.0},
    {"sku": "sku-1003", "name": "Mesh Notebook", "price": 9.75},
]

app = FastAPI(title="ReleaseGates Catalog", version=SERVICE_VERSION)


async def maybe_inject_fault() -> None:
    """Simulate a bad release or slow dependency for the progressive-delivery demo."""
    if FAULT_LATENCY_MS:
        await asyncio.sleep(FAULT_LATENCY_MS / 1000)
    if FAULT_RATE > 0 and random.random() < FAULT_RATE:
        raise HTTPException(status_code=503, detail="injected catalog fault")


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


@app.get("/api/catalog")
async def catalog() -> dict[str, Any]:
    await maybe_inject_fault()
    return {
        "service": SERVICE_NAME,
        "version": SERVICE_VERSION,
        "items": ITEMS,
        "uptime_seconds": round(time.time() - START_TIME, 3),
    }
