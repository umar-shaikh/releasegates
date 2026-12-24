from fastapi.testclient import TestClient

from app import main

client = TestClient(main.app)


def test_healthz() -> None:
    response = client.get("/healthz")
    assert response.status_code == 200
    assert response.json()["service"] == "catalog"


def test_catalog_returns_items(monkeypatch) -> None:
    monkeypatch.setattr(main, "FAULT_RATE", 0.0)
    response = client.get("/api/catalog")
    assert response.status_code == 200
    payload = response.json()
    assert payload["service"] == "catalog"
    assert payload["items"]


def test_catalog_injected_fault(monkeypatch) -> None:
    monkeypatch.setattr(main, "FAULT_RATE", 1.0)
    response = client.get("/api/catalog")
    assert response.status_code == 503
    assert response.json()["detail"] == "injected catalog fault"


def test_metrics_endpoint() -> None:
    response = client.get("/metrics")
    assert response.status_code == 200
    assert "http_requests_total" in response.text
