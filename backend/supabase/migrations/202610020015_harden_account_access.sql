begin;

-- Evaluate only the calling account, outside profile RLS to avoid recursion.
-- FastAPI uses service_role; existing API joins and responses are unchanged.
create or replace function public.is_active_account()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and not is_suspended
  );
$$;
revoke all on function public.is_active_account() from public, anon, authenticated;
grant execute on function public.is_active_account() to authenticated, service_role;

-- Public account details are projected by FastAPI; private profile fields
-- (notably phone and email) must not be readable across accounts over REST.
drop policy if exists "authenticated users read profiles" on public.profiles;
create policy "authenticated users read profiles" on public.profiles
for select to authenticated using (
  id = (select auth.uid()) and (select public.is_active_account())
);
drop policy if exists "users update their own profile" on public.profiles;
create policy "users update their own profile" on public.profiles
for update to authenticated
using (id = (select auth.uid()) and (select public.is_active_account()))
with check (id = (select auth.uid()) and (select public.is_active_account()));

drop policy if exists "authenticated users read visible items" on public.items;
create policy "authenticated users read visible items" on public.items
for select to authenticated using (
  (select public.is_active_account()) and (
    moderation_status = 'active' or owner_id = (select auth.uid())
    or exists (
      select 1 from public.profiles
      where id = (select auth.uid()) and role = 'admin' and not is_suspended
    )
  )
);

drop policy if exists "users read their notifications" on public.notifications;
create policy "users read their notifications" on public.notifications
for select to authenticated using (
  user_id = (select auth.uid()) and (select public.is_active_account())
);
drop policy if exists "users update their notifications" on public.notifications;
create policy "users update their notifications" on public.notifications
for update to authenticated
using (user_id = (select auth.uid()) and (select public.is_active_account()))
with check (user_id = (select auth.uid()) and (select public.is_active_account()));

-- A column REVOKE does not cancel a table-wide UPDATE grant. Remove the
-- table privilege first, then grant just the two user-controlled flags.
revoke update on public.notifications from authenticated;
grant update (is_read, is_deleted) on public.notifications to authenticated;

commit;
