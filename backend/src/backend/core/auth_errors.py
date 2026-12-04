from fastapi import HTTPException
from supabase_auth.errors import (
    AuthApiError,
    AuthInvalidCredentialsError,
    AuthInvalidJwtError,
    AuthSessionMissingError,
)


def auth_failure(exc: Exception, invalid_detail: str) -> HTTPException:
    """Only reject the session when Supabase actually rejects credentials."""
    if isinstance(exc, AuthApiError):
        if exc.status == 429:
            return HTTPException(429, "Too many attempts. Please try again later.")
        if 400 <= exc.status < 500:
            return HTTPException(401, invalid_detail)
    if isinstance(
        exc, (AuthInvalidCredentialsError, AuthInvalidJwtError, AuthSessionMissingError)
    ):
        return HTTPException(401, invalid_detail)
    return HTTPException(503, "Authentication service is temporarily unavailable. Please try again.")
