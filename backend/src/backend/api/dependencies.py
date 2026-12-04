from typing import Annotated

from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from backend.core.auth_errors import auth_failure
from backend.core.supabase import get_supabase_client
from backend.schemas.auth import UserProfile

bearer = HTTPBearer(auto_error=False)


def get_current_user(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
) -> UserProfile:
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Authentication required")
    try:
        client = get_supabase_client()
        response = client.auth.get_user(credentials.credentials)
    except Exception as exc:
        raise auth_failure(exc, "Invalid or expired token") from exc
    if response is None or response.user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid or expired token")
    try:
        row = (
            client.table("profiles")
            .select("*")
            .eq("id", str(response.user.id))
            .single()
            .execute()
            .data
        )
    except Exception as exc:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "User profile could not be loaded. Please try again.") from exc
    if not row:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "User profile is unavailable")
    if row.get("is_suspended"):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Account is suspended")
    values = dict(row)
    values.setdefault("email", response.user.email)
    return UserProfile(**values)


CurrentUser = Annotated[UserProfile, Depends(get_current_user)]
