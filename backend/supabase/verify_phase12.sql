-- Read-only checks for Supabase SQL Editor after applying migrations 001-015.
-- This reports metadata only; no account, rental, or review records are read.
select c.relname as table_name, c.relrowsecurity as rls_enabled
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public'
  and c.relname in ('profiles', 'items', 'rental_requests', 'reviews', 'notifications')
order by c.relname;

select tablename, policyname, cmd, qual, with_check from pg_policies
where schemaname = 'public'
  and tablename in ('profiles', 'items', 'rental_requests', 'reviews', 'notifications')
order by tablename, policyname;

-- Both must be false, while can_mark_read and can_dismiss must be true.
select
  has_table_privilege('authenticated', 'public.notifications', 'UPDATE') as can_update_all,
  has_column_privilege('authenticated', 'public.notifications', 'message', 'UPDATE') as can_rewrite_message,
  has_column_privilege('authenticated', 'public.notifications', 'is_read', 'UPDATE') as can_mark_read,
  has_column_privilege('authenticated', 'public.notifications', 'is_deleted', 'UPDATE') as can_dismiss;

-- Only service_role may execute transaction functions.
select p.proname,
  has_function_privilege('anon', p.oid, 'EXECUTE') as anon_execute,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') as authenticated_execute,
  has_function_privilege('service_role', p.oid, 'EXECUTE') as service_execute
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('create_rental_request', 'transition_rental_request', 'create_rental_review');
