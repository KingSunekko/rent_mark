begin;

-- Restores the exact pre-015 access model without changing account records.
-- Use only when rolling back this deployment: prior policies are broader.
drop policy if exists "authenticated users read profiles" on public.profiles;
create policy "authenticated users read profiles" on public.profiles
for select to authenticated using ((select auth.uid()) is not null);
drop policy if exists "users update their own profile" on public.profiles;
create policy "users update their own profile" on public.profiles
for update to authenticated
using (id = (select auth.uid())) with check (id = (select auth.uid()));

drop policy if exists "authenticated users read visible items" on public.items;
create policy "authenticated users read visible items" on public.items
for select to authenticated using (
  moderation_status = 'active' or owner_id = (select auth.uid())
  or exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'admin' and not is_suspended
  )
);

drop policy if exists "users read their notifications" on public.notifications;
create policy "users read their notifications" on public.notifications
for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "users update their notifications" on public.notifications;
create policy "users update their notifications" on public.notifications
for update to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke update (is_read, is_deleted) on public.notifications from authenticated;
grant update on public.notifications to authenticated;

drop function if exists public.is_active_account();
commit;
