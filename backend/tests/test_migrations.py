from pathlib import Path


MIGRATIONS = Path(__file__).parents[1] / "supabase" / "migrations"


def test_return_tracking_function_has_a_valid_rejection_reason_default() -> None:
    sql = (MIGRATIONS / "202609080009_add_return_tracking.sql").read_text()

    assert "p_rejection_reason text default ''" in sql
    assert "need this money" not in sql


def test_environment_example_contains_placeholders_only() -> None:
    content = (Path(__file__).parents[1] / ".env.example").read_text()

    assert "https://your-project-ref.supabase.co" in content
    assert "your-server-only-service-role-key" in content

def test_unified_migration_preserves_transaction_guards_and_rollback():
    sql = (MIGRATIONS / "202610020014_unified_public_accounts.sql").read_text()
    rollback = (MIGRATIONS.parent / "rollbacks" / "202610020014_unified_public_accounts.sql").read_text()
    for function in ["create_rental_request", "transition_rental_request", "create_rental_review"]:
        assert f"create or replace function public.{function}(" in sql
        assert f"create or replace function public.{function}(" in rollback
    for guard in ["retry_conflict", "own_item", "invalid_dates", "date_conflict", "invalid_transition", "rental_not_completed", "review_exists", "for update"]:
        assert guard in sql
    assert "v_actor.role <> 'owner'" not in sql
    assert "v_actor.role <> 'renter'" not in sql
    assert "v_request.owner_id <> p_actor_id" in sql
    assert "v_request.renter_id <> p_actor_id" in sql
    assert "v_request.renter_id <> p_renter_id" in sql
    assert "p.id in (v_request.renter_id, v_request.owner_id)" in sql
    assert "v_owner.is_suspended" in sql
    assert "v_actor.role <> 'owner'" in rollback
    assert "v_renter.role <> 'renter'" in rollback
    assert "delete from" not in rollback.lower()


def test_account_access_migration_preserves_records_and_limits_notification_writes():
    sql = (MIGRATIONS / "202610020015_harden_account_access.sql").read_text()
    rollback = (MIGRATIONS.parent / "rollbacks" / "202610020015_harden_account_access.sql").read_text()
    for text in [sql, rollback]:
        assert "delete from" not in text.lower()
        assert "truncate" not in text.lower()
        assert "drop table" not in text.lower()
    assert "security definer set search_path = ''" in sql
    assert "id = (select auth.uid()) and not is_suspended" in sql
    assert "grant update (is_read, is_deleted)" in sql
    assert "revoke update on public.notifications from authenticated;" in sql
    assert "id = (select auth.uid()) and (select public.is_active_account())" in sql
    assert "drop function if exists public.is_active_account();" in rollback
