"""Offline unit tests for the Sustainability service skeleton (AB#924)."""

from fastapi.testclient import TestClient

from app import main

client = TestClient(main.app)


def test_healthz_ok():
    r = client.get("/healthz")
    assert r.status_code == 200
    assert r.json() == {"status": "ok", "service": "sustainability"}


def test_readyz_reports_dataset():
    r = client.get("/readyz")
    assert r.status_code == 200
    body = r.json()
    assert body["status"] == "ready"
    assert body["neighborhoods"] >= 1


def test_readyz_503_when_dataset_missing(monkeypatch, tmp_path):
    main.load_dataset.cache_clear()
    monkeypatch.setattr(main, "DATA_FILE", tmp_path / "missing.json")
    try:
        r = client.get("/readyz")
        assert r.status_code == 503
    finally:
        main.load_dataset.cache_clear()


def test_list_neighborhoods():
    r = client.get("/api/v1/neighborhoods")
    assert r.status_code == 200
    ids = [n["id"] for n in r.json()["neighborhoods"]]
    assert "riverside" in ids


def test_guidance_is_grounded_in_dataset():
    r = client.get("/api/v1/guidance/market-square")
    assert r.status_code == 200
    body = r.json()
    assert body["airQuality"] == {"index": 148, "band": "Moderate"}
    assert body["heatRisk"] == "high"
    assert len(body["greenActions"]) == 2
    assert body["source"]["dataset"] == "guardianmesh-curated-sustainability-sample"


def test_guidance_topic_filter():
    r = client.get("/api/v1/guidance/green-park", params={"topic": "heat"})
    assert r.status_code == 200
    body = r.json()
    assert body["heatRisk"] == "low"
    assert "airQuality" not in body and "greenActions" not in body


def test_guidance_rejects_unknown_topic():
    r = client.get("/api/v1/guidance/green-park", params={"topic": "weather"})
    assert r.status_code == 422


def test_guidance_unknown_neighborhood_404():
    r = client.get("/api/v1/guidance/atlantis")
    assert r.status_code == 404


def test_guidance_id_is_case_insensitive():
    assert client.get("/api/v1/guidance/Riverside").status_code == 200
