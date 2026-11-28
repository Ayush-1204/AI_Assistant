"""Regression tests for the endpoint hardening (skills RCE, media traversal/SSRF, voice auth, OAuth redirect)."""
import pytest
from fastapi.testclient import TestClient
from starlette.websockets import WebSocketDisconnect

from app.config import settings
from app.main import app
from app.routers.auth import _is_allowed_frontend
from app.routers.voice import _resolve_user_id_from_token
from app.utils.jwt import create_access_token

# Not used as a context manager, so the lifespan (scheduler, reflection loop) never starts.
client = TestClient(app)


def test_skill_install_requires_auth():
    res = client.post("/skills/install", json={"name": "x", "url": "https://example.com/x.py"})
    assert res.status_code == 401


def test_skill_list_requires_auth():
    assert client.get("/skills/list").status_code == 401


def test_skill_install_disabled_by_default():
    assert settings.ENABLE_SKILL_INSTALL is False


def test_budgets_requires_auth():
    assert client.get("/dashboard/budgets").status_code == 401


def test_tts_and_transcribe_require_auth():
    assert client.post("/voice/tts", json={"text": "hi"}).status_code == 401
    assert client.post("/voice/transcribe", files={"file": ("a.webm", b"x")}).status_code == 401


def test_generated_media_blocks_traversal(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "UPLOAD_DIR", str(tmp_path))
    (tmp_path / "secret.env").write_text("SECRET_KEY=leak")
    user_dir = tmp_path / "user_1"
    user_dir.mkdir()

    for name in ["..%5Csecret.env", "..%2Fsecret.env", "..\\secret.env", "secret.env"]:
        res = client.get(f"/media/generated/1/{name}")
        assert res.status_code == 404, name
        assert "leak" not in res.text


def test_generated_media_serves_user_image(tmp_path, monkeypatch):
    monkeypatch.setattr(settings, "UPLOAD_DIR", str(tmp_path))
    user_dir = tmp_path / "user_1"
    user_dir.mkdir()
    (user_dir / "abc.png").write_bytes(b"\x89PNG fake")

    res = client.get("/media/generated/1/abc.png")
    assert res.status_code == 200
    assert res.headers["content-type"] == "image/png"


def test_media_proxy_blocks_internal_hosts():
    for url in ["http://127.0.0.1:8000/health", "http://localhost/", "http://169.254.169.254/latest", "file:///C:/Windows/win.ini"]:
        res = client.get("/media/proxy", params={"url": url})
        assert res.status_code == 400, url


def test_voice_token_resolution():
    assert _resolve_user_id_from_token(None) is None
    assert _resolve_user_id_from_token("not-a-jwt") is None
    assert _resolve_user_id_from_token(create_access_token(42)) == 42


def test_voice_websocket_rejects_missing_token():

    with pytest.raises(WebSocketDisconnect):
        with client.websocket_connect("/voice/dictate"):
            pass


def test_oauth_frontend_allowlist():
    assert _is_allowed_frontend("http://localhost:8080")
    assert _is_allowed_frontend("http://127.0.0.1:53211/")
    assert not _is_allowed_frontend("https://evil.com")
    assert not _is_allowed_frontend("http://localhost.evil.com")
    assert not _is_allowed_frontend("http://localhost:8080@evil.com")


def test_oauth_init_rejects_foreign_frontend():
    res = client.get("/auth/google/init", params={"frontend_url": "https://evil.com"})
    assert res.status_code == 400


def test_google_link_callback_redirects_back_to_app():
    # Used to return raw JSON, leaving the browser stranded on the API origin
    res = client.get("/auth/google/callback", params={"code": "x", "state": "unknown-state"}, follow_redirects=False)
    assert res.status_code in (302, 307)
    location = res.headers["location"]
    assert location.startswith("http://localhost:8080/#/settings?google=error")


def test_google_link_rejects_foreign_frontend():
    res = client.get("/auth/google/login", params={"frontend_url": "https://evil.com"})
    assert res.status_code in (400, 401)


def test_cors_allows_localhost_only():
    ok = client.options("/health", headers={"Origin": "http://localhost:5000", "Access-Control-Request-Method": "GET"})
    bad = client.options("/health", headers={"Origin": "https://evil.com", "Access-Control-Request-Method": "GET"})
    assert ok.headers.get("access-control-allow-origin") == "http://localhost:5000"
    assert "access-control-allow-origin" not in bad.headers


def test_app_launcher_matches_exact_process_names():
    from app.services.ai.tools.app_launcher import _PROTECTED_PROCESSES, _process_stem

    assert _process_stem("Chrome.EXE") == "chrome"
    assert _process_stem("spotify") == "spotify"
    assert "explorer" in _PROTECTED_PROCESSES and "python" in _PROTECTED_PROCESSES
    # The old substring match would have treated "e" as matching almost every process
    assert _process_stem("e") != _process_stem("explorer.exe")
