from types import SimpleNamespace
from unittest.mock import MagicMock

import pytest
from fastapi.testclient import TestClient
from postgrest.exceptions import APIError
from supabase_auth.errors import AuthApiError, AuthRetryableError

from backend.api import dependencies
from backend.api.routes import auth as auth_routes
from backend.api.dependencies import get_current_user
from backend.main import app
from backend.schemas.auth import UserProfile

client = TestClient(app)


def test_registration_saves_required_profile_email_and_returns_session(monkeypatch) -> None:
    service = MagicMock()
    service.auth.admin.create_user.return_value = SimpleNamespace(
        user=SimpleNamespace(id="new-user", email="new@example.com")
    )
    saved_profiles = []

    def insert_profile(values):
        # Enforce the same required column as migration 012.
        if not values.get("email"):
            raise APIError({
                "message": 'null value in column "email" violates not-null constraint',
                "code": "23502", "hint": None, "details": None,
            })
        saved_profiles.append(dict(values))
        return MagicMock()

    service.table.return_value.insert.side_effect = insert_profile
    auth_client = MagicMock()
    auth_client.auth.sign_in_with_password.return_value = SimpleNamespace(
        user=SimpleNamespace(id="new-user", email="new@example.com"),
        session=SimpleNamespace(
            access_token="access-token", refresh_token="refresh-token", expires_in=3600,
        ),
    )
    monkeypatch.setattr(auth_routes, "get_supabase_client", lambda: service)
    monkeypatch.setattr(auth_routes, "create_client", lambda *_: auth_client)
    monkeypatch.setattr(auth_routes, "get_settings", lambda: SimpleNamespace(
        supabase_url="https://example.supabase.co",
        supabase_service_role_key=SimpleNamespace(get_secret_value=lambda: "test-key"),
    ))

    response = client.post("/api/v1/auth/register", json={
        "email": "new@example.com", "password": "strong-password",
        "name": "New User", "community": "Guihing",
    })

    assert response.status_code == 201
    assert saved_profiles == [{
        "id": "new-user", "email": "new@example.com", "name": "New User",
        "community": "Guihing", "role": "renter",
    }]
    assert response.json()["user"]["email"] == "new@example.com"
    assert response.json()["access_token"] == "access-token"
    service.auth.admin.delete_user.assert_not_called()


def test_registration_rejects_admin_role_before_database_access() -> None:
    response = client.post(
        "/api/v1/auth/register",
        json={
            "email": "admin-candidate@example.com",
            "password": "strong-password",
            "name": "Admin Candidate",
            "community": "Davao Community",
            "role": "admin",
        },
    )
    assert response.status_code == 422


def test_registration_validates_password_length() -> None:
    response = client.post(
        "/api/v1/auth/register",
        json={
            "email": "renter@example.com",
            "password": "short",
            "name": "Test Renter",
            "community": "Davao Community",
            "role": "renter",
        },
    )
    assert response.status_code == 422


def test_registration_reports_an_existing_email(monkeypatch) -> None:
    service_client = MagicMock()
    service_client.auth.admin.create_user.side_effect = Exception(
        "User already registered"
    )
    monkeypatch.setattr(
        auth_routes, "get_supabase_client", lambda: service_client
    )

    response = client.post(
        "/api/v1/auth/register",
        json={
            "email": "existing@example.com",
            "password": "strong-password",
            "name": "Existing User",
            "community": "Davao Community",
            "role": "renter",
        },
    )

    assert response.status_code == 409
    assert response.json()["detail"] == (
        "An account with this email already exists."
    )


def test_registration_recognizes_supabase_email_exists_code(monkeypatch) -> None:
    service_client = MagicMock()
    service_client.auth.admin.create_user.side_effect = Exception("email_exists")
    monkeypatch.setattr(
        auth_routes, "get_supabase_client", lambda: service_client
    )

    response = client.post(
        "/api/v1/auth/register",
        json={
            "email": "existing@example.com",
            "password": "strong-password",
            "name": "Existing User",
            "community": "Davao Community",
            "role": "renter",
        },
    )

    assert response.status_code == 409
    assert response.json()["detail"] == (
        "An account with this email already exists."
    )


def test_me_requires_bearer_token() -> None:
    response = client.get("/api/v1/auth/me")
    assert response.status_code == 401
    assert response.json()["detail"] == "Authentication required"


def test_profile_update_requires_bearer_token() -> None:
    response = client.patch("/api/v1/auth/me", json={"name": "Updated Name"})
    assert response.status_code == 401


def test_refresh_accepts_short_opaque_supabase_tokens(monkeypatch) -> None:
    _mock_refresh(monkeypatch, suspended=False)

    response = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": "4bi6tpvkc24n"},
    )

    assert response.status_code == 200


def _mock_refresh(monkeypatch, *, suspended: bool) -> None:
    auth_client = MagicMock()
    auth_client.auth.refresh_session.return_value = SimpleNamespace(
        user=SimpleNamespace(id="user-123", email="renter@example.com"),
        session=SimpleNamespace(
            access_token="access-token",
            refresh_token="next-refresh-token",
            expires_in=3600,
        ),
    )
    table = MagicMock()
    table.select.return_value.eq.return_value.single.return_value.execute.return_value.data = {
        "id": "user-123",
        "name": "Test Renter",
        "community": "Davao Community",
        "role": "renter",
        "is_suspended": suspended,
    }
    service_client = MagicMock()
    service_client.table.return_value = table
    secret = SimpleNamespace(get_secret_value=lambda: "service-role-key")

    monkeypatch.setattr(auth_routes, "create_client", lambda *_: auth_client)
    monkeypatch.setattr(
        auth_routes,
        "get_settings",
        lambda: SimpleNamespace(
            supabase_url="https://example.supabase.co",
            supabase_service_role_key=secret,
        ),
    )
    monkeypatch.setattr(auth_routes, "get_supabase_client", lambda: service_client)


def test_refresh_returns_a_new_session(monkeypatch) -> None:
    _mock_refresh(monkeypatch, suspended=False)

    response = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": "valid-refresh-token-value"},
    )

    assert response.status_code == 200
    assert response.json()["access_token"] == "access-token"
    assert response.json()["user"]["id"] == "user-123"


def test_refresh_rejects_a_suspended_user(monkeypatch) -> None:
    _mock_refresh(monkeypatch, suspended=True)

    response = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": "valid-refresh-token-value"},
    )

    assert response.status_code == 403
    assert response.json()["detail"] == "Account is suspended"


def test_avatar_upload_uses_authenticated_user_path(monkeypatch) -> None:
    user = UserProfile(
        id="user-123", email="renter@example.com", name="Renter",
        community="Davao", role="renter",
    )
    app.dependency_overrides[get_current_user] = lambda: user
    service = MagicMock()
    storage = service.storage.from_.return_value
    storage.get_public_url.return_value = "https://example.supabase.co/storage/v1/object/public/profile-images/user-123/new.png"
    service.table.return_value.update.return_value.eq.return_value.execute.return_value.data = {
        "id": user.id, "name": user.name, "community": user.community,
        "role": user.role, "avatar_url": storage.get_public_url.return_value,
    },
    monkeypatch.setattr(auth_routes, "get_supabase_client", lambda: service)
    try:
        response = client.put(
            "/api/v1/auth/me/avatar",
            files={"image": ("photo.png", b"\x89PNG\r\n\x1a\ncontents", "image/png")},
        )
        assert response.status_code == 200
        assert response.json()["avatar_url"] == storage.get_public_url.return_value
        path = storage.upload.call_args.args[0]
        assert path.startswith("user-123/") and path.endswith(".png")
        service.table.return_value.update.assert_called_with({"avatar_url": storage.get_public_url.return_value})
    finally:
        app.dependency_overrides.clear()


def test_avatar_upload_rejects_spoofed_image_before_storage(monkeypatch) -> None:
    user = UserProfile(
        id="user-123", email="renter@example.com", name="Renter",
        community="Davao", role="renter",
    )
    app.dependency_overrides[get_current_user] = lambda: user
    service = MagicMock()
    monkeypatch.setattr(auth_routes, "get_supabase_client", lambda: service)
    try:
        response = client.put(
            "/api/v1/auth/me/avatar",
            files={"image": ("photo.png", b"not a PNG", "image/png")},
        )
        assert response.status_code == 422
        service.storage.from_.assert_not_called()
    finally:
        app.dependency_overrides.clear()


def test_avatar_removal_clears_profile_before_deleting_owned_object(monkeypatch) -> None:
    user = UserProfile(
        id="user-123", email="renter@example.com", name="Renter",
        community="Davao", role="renter",
        avatar_url="https://example.supabase.co/storage/v1/object/public/profile-images/user-123/old.png",
    )
    app.dependency_overrides[get_current_user] = lambda: user
    service = MagicMock()
    service.table.return_value.update.return_value.eq.return_value.execute.return_value.data = ({
        "id": user.id, "name": user.name, "community": user.community,
        "role": user.role, "avatar_url": None,
    },)
    monkeypatch.setattr(auth_routes, "get_supabase_client", lambda: service)
    try:
        response = client.delete("/api/v1/auth/me/avatar")
        assert response.status_code == 200
        assert response.json()["avatar_url"] is None
        service.table.return_value.update.assert_called_with({"avatar_url": None})
        service.storage.from_.return_value.remove.assert_called_once_with(["user-123/old.png"])
    finally:
        app.dependency_overrides.clear()


def test_profile_update_rejects_client_avatar_url() -> None:
    user = UserProfile(
        id="user-123", email="renter@example.com", name="Renter",
        community="Davao", role="renter",
    )
    app.dependency_overrides[get_current_user] = lambda: user
    try:
        response = client.patch(
            "/api/v1/auth/me",
            json={"avatar_url": "https://attacker.example/avatar.png"},
        )
        assert response.status_code == 422
    finally:
        app.dependency_overrides.clear()

def test_registration_without_role_defaults_to_public_renter():
    from backend.schemas.auth import RegisterRequest, PublicRole
    request = RegisterRequest(email="new@example.com", password="strong-password", name="New User", community="Davao")
    assert request.role == PublicRole.renter


@pytest.mark.parametrize("field", ["name", "community"])
def test_registration_rejects_whitespace_before_database_access(field, monkeypatch):
    service = MagicMock()
    monkeypatch.setattr(auth_routes, "get_supabase_client", lambda: service)
    payload = {"email": "new@example.com", "password": "strong-password",
               "name": "New User", "community": "Davao", field: "  "}
    assert client.post("/api/v1/auth/register", json=payload).status_code == 422
    service.auth.admin.create_user.assert_not_called()


@pytest.mark.parametrize("endpoint,method,body", [
    ("login", "sign_in_with_password", {"email": "user@example.com", "password": "secret-password"}),
    ("refresh", "refresh_session", {"refresh_token": "token"}),
])
@pytest.mark.parametrize("error,expected", [
    (AuthApiError("Invalid credentials", 400, "invalid_credentials"), 401),
    (AuthApiError("Rate limited", 429, "over_request_rate_limit"), 429),
    (AuthRetryableError("Temporary outage", 503), 503),
    (TimeoutError("Temporary outage"), 503),
])
def test_auth_distinguishes_rejected_credentials_from_outage(
    monkeypatch, endpoint, method, body, error, expected
):
    _mock_refresh(monkeypatch, suspended=False)
    auth_client = MagicMock()
    getattr(auth_client.auth, method).side_effect = error
    monkeypatch.setattr(auth_routes, "create_client", lambda *_: auth_client)
    response = client.post(f"/api/v1/auth/{endpoint}", json=body)
    assert response.status_code == expected


def test_current_user_database_outage_does_not_expire_valid_session(monkeypatch):
    service = MagicMock()
    service.auth.get_user.return_value = SimpleNamespace(
        user=SimpleNamespace(id="user-123", email="user@example.com")
    )
    service.table.return_value.select.return_value.eq.return_value.single.return_value.execute.side_effect = TimeoutError()
    monkeypatch.setattr(dependencies, "get_supabase_client", lambda: service)
    response = client.get("/api/v1/auth/me", headers={"Authorization": "Bearer valid-token"})
    assert response.status_code == 503


def test_current_user_rejects_suspended_account_on_existing_token(monkeypatch):
    service = MagicMock()
    service.auth.get_user.return_value = SimpleNamespace(
        user=SimpleNamespace(id="user-123", email="user@example.com")
    )
    service.table.return_value.select.return_value.eq.return_value.single.return_value.execute.return_value.data = {
        "id": "user-123", "name": "User", "community": "Davao",
        "role": "renter", "is_suspended": True,
    }
    monkeypatch.setattr(dependencies, "get_supabase_client", lambda: service)
    response = client.get("/api/v1/auth/me", headers={"Authorization": "Bearer valid-token"})
    assert response.status_code == 403
    assert response.json()["detail"] == "Account is suspended"


def test_profile_update_rejects_whitespace_name(monkeypatch):
    user = UserProfile(id="user-123", email="user@example.com", name="User",
                       community="Davao", role="renter")
    app.dependency_overrides[get_current_user] = lambda: user
    service = MagicMock()
    monkeypatch.setattr(auth_routes, "get_supabase_client", lambda: service)
    try:
        assert client.patch("/api/v1/auth/me", json={"name": "  "}).status_code == 422
        service.table.assert_not_called()
    finally:
        app.dependency_overrides.clear()
