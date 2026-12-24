import httpx
from fastapi.testclient import TestClient

from app import main

client = TestClient(main.app)


async def fake_catalog() -> list[dict[str, object]]:
    return [{"sku": "sku-1001", "name": "ReleaseGate Mug", "price": 12.5}]


async def broken_catalog() -> list[dict[str, object]]:
    raise httpx.ConnectError("catalog unavailable")


def test_healthz() -> None:
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.json()["service"] == "orders"


def test_order_uses_catalog(monkeypatch) -> None:
    monkeypatch.setattr(main, "FAULT_RATE", 0.0)
    monkeypatch.setattr(main, "fetch_catalog", fake_catalog)
    response = client.get("/api/orders")
    assert response.status_code == 200
    payload = response.json()
    assert payload["service"] == "orders"
    assert payload["order_id"].startswith("ord-")
    assert payload["items"][0]["sku"] == "sku-1001"


def test_order_reports_catalog_failure(monkeypatch) -> None:
    monkeypatch.setattr(main, "FAULT_RATE", 0.0)
    monkeypatch.setattr(main, "fetch_catalog", broken_catalog)
    response = client.get("/api/orders")
    assert response.status_code == 502
    assert response.json()["detail"] == "catalog dependency unavailable"


def test_order_injected_fault(monkeypatch) -> None:
    monkeypatch.setattr(main, "FAULT_RATE", 1.0)
    response = client.get("/api/orders")
    assert response.status_code == 503
    assert response.json()["detail"] == "injected orders fault"
