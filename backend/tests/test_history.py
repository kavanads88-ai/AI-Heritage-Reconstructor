from fastapi.testclient import TestClient
from app.main import create_app
from app.services import history_db

client = TestClient(create_app())


def test_history_db_operations():
    history_db.clear_scan_history()

    rec = history_db.add_scan_record(
        filename="test_stone_chariot.jpg",
        prediction="Stone Chariot",
        confidence_score=0.985,
        confidence_percentage="98.5%",
        is_valid_monument=True,
        damage_area_percent=5.2,
        regions_found=12,
    )
    assert rec["prediction"] == "Stone Chariot"

    history = history_db.get_scan_history()
    assert len(history) >= 1
    assert history[0]["filename"] == "test_stone_chariot.jpg"

    cleared = history_db.clear_scan_history()
    assert cleared >= 1
    assert len(history_db.get_scan_history()) == 0


def test_history_api_endpoints():
    r_get = client.get("/history")
    assert r_get.status_code == 200
    assert isinstance(r_get.json(), list)

    r_del = client.delete("/history")
    assert r_del.status_code == 200
    assert r_del.json()["status"] == "success"
