"""Read-only Phase 12 deployment check; run from backend with uv run tools/check_supabase_readiness.py.

Reads schema/storage metadata only. Does not create accounts, upload images,
execute transaction RPCs, or print credentials or application records.
"""

import sys

import httpx
from supabase import ClientOptions, create_client

from backend.core.config import get_settings


TABLE_COLUMNS = {
    "profiles": "id,email,name,community,role,avatar_url,phone,bio,is_suspended,suspension_reason,suspended_at",
    "items": "id,owner_id,image_paths,discount_percent,city,barangay,meeting_point,pickup_instructions,moderation_status,moderation_reason",
    "rental_requests": "id,renter_id,owner_id,client_request_id,daily_price_centavos,total_centavos,status,started_at,return_requested_at,completed_at",
    "reviews": "id,rental_request_id,item_id,renter_id,owner_id,rating,comment",
    "notifications": "id,user_id,kind,is_read,is_deleted,dedupe_key",
}


def main() -> int:
    settings = get_settings()
    if not settings.supabase_configured:
        print("FAIL configuration: set backend Supabase environment variables.")
        return 1
    secret = settings.supabase_service_role_key.get_secret_value()
    service = create_client(
        settings.supabase_url,
        secret,
        options=ClientOptions(
            persist_session=False,
            auto_refresh_token=False,
            postgrest_client_timeout=10,
            storage_client_timeout=10,
        ),
    )
    failed = False
    for table, columns in TABLE_COLUMNS.items():
        try:
            # limit(0) validates column existence without returning user data.
            service.table(table).select(columns).limit(0).execute()
            print(f"PASS schema: {table}")
        except Exception as exc:
            print(f"FAIL schema: {table} ({type(exc).__name__}; check migrations/connectivity)")
            failed = True
    for bucket, size_limit in [("item-images", 5 * 1024 * 1024), ("profile-images", 2 * 1024 * 1024)]:
        try:
            info = service.storage.get_bucket(bucket)
            if not info.public or info.file_size_limit != size_limit:
                raise ValueError("Bucket configuration mismatch")
            print(f"PASS storage: {bucket}")
        except Exception as exc:
            print(f"FAIL storage: {bucket} ({type(exc).__name__}; check bucket migration/configuration)")
            failed = True
    try:
        response = httpx.get(
            f"{settings.supabase_url.rstrip('/')}/rest/v1/",
            headers={"apikey": secret, "Authorization": f"Bearer {secret}"},
            timeout=10,
        )
        response.raise_for_status()
        paths = response.json().get("paths", {})
        for function in ["create_rental_request", "transition_rental_request", "create_rental_review", "is_active_account"]:
            if f"/rpc/{function}" not in paths:
                print(f"FAIL RPC metadata: {function}")
                failed = True
            else:
                print(f"PASS RPC metadata: {function}")
    except Exception as exc:
        print(f"FAIL RPC metadata ({type(exc).__name__}; check connectivity/schema exposure)")
        failed = True
    print("RLS behavior and full rental flows still require live verification; use supabase/verify_phase12.sql for access metadata.")
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
