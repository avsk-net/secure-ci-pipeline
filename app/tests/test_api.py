from fastapi.testclient import TestClient

from notes.main import app

client = TestClient(app)


def test_health():
    assert client.get("/healthz").json() == {"status": "ok"}


def test_sha256_known_value():
    r = client.get("/sha256", params={"text": "abc"})
    assert (
        r.json()["sha256"]
        == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    )


def test_rejects_large_input():
    assert client.get("/sha256", params={"text": "x" * 2000}).status_code == 413
