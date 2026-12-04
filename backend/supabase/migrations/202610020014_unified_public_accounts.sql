begin;

-- Public capabilities follow participant IDs; profile.role remains unchanged.
create or replace function public.create_rental_request(
  p_renter_id uuid, p_client_request_id uuid, p_item_id uuid,
  p_start_date date, p_end_date date, p_message text, p_pickup_method text
) returns setof public.rental_requests
language plpgsql security definer set search_path = '' as $$
declare
  v_renter public.profiles%rowtype;
  v_owner public.profiles%rowtype;
  v_item public.items%rowtype;
  v_existing public.rental_requests%rowtype;
  v_days integer;
  v_daily bigint;
begin
  select * into v_renter from public.profiles where id = p_renter_id for update;
  if not found or v_renter.role not in ('renter', 'owner') or v_renter.is_suspended then
    raise exception using errcode = 'P0001', message = 'renter_required';
  end if;
  select * into v_existing from public.rental_requests
    where renter_id = p_renter_id and client_request_id = p_client_request_id;
  if found then
    if v_existing.item_id <> p_item_id or v_existing.start_date <> p_start_date
      or v_existing.end_date <> p_end_date or v_existing.message <> btrim(p_message)
      or v_existing.pickup_method <> p_pickup_method then
      raise exception using errcode = 'P0001', message = 'retry_conflict';
    end if;
    return next v_existing;
    return;
  end if;
  if p_start_date < (now() at time zone 'Asia/Manila')::date
    or p_end_date < p_start_date or p_end_date - p_start_date + 1 > 365 then
    raise exception using errcode = 'P0001', message = 'invalid_dates';
  end if;
  select * into v_item from public.items where id = p_item_id for update;
  if not found or v_item.moderation_status <> 'active' then
    raise exception using errcode = 'P0001', message = 'item_not_found';
  end if;
  if v_item.owner_id = p_renter_id then
    raise exception using errcode = 'P0001', message = 'own_item';
  end if;
  select * into v_owner from public.profiles where id = v_item.owner_id;
  if not found or v_owner.is_suspended or v_owner.role not in ('renter', 'owner')
    or v_item.availability = 'unavailable' then
    raise exception using errcode = 'P0001', message = 'item_unavailable';
  end if;
  if exists (select 1 from public.rental_requests r where r.item_id = p_item_id
    and r.status in ('approved', 'active', 'return_requested')
    and r.start_date <= p_end_date and r.end_date >= p_start_date) then
    raise exception using errcode = 'P0001', message = 'date_conflict';
  end if;
  v_days := p_end_date - p_start_date + 1;
  v_daily := v_item.price_per_day::bigint * (100 - v_item.discount_percent);
  return query insert into public.rental_requests (
    client_request_id, item_id, renter_id, owner_id, renter_name, item_snapshot,
    start_date, end_date, duration_days, daily_price_centavos, total_centavos,
    message, pickup_method
  ) values (
    p_client_request_id, p_item_id, p_renter_id, v_item.owner_id, v_renter.name,
    to_jsonb(v_item) || jsonb_build_object('owner_name', v_owner.name),
    p_start_date, p_end_date, v_days, v_daily, v_daily * v_days,
    btrim(p_message), p_pickup_method
  ) returning *;
end;
$$;
revoke all on function public.create_rental_request(uuid, uuid, uuid, date, date, text, text) from public, anon, authenticated;
grant execute on function public.create_rental_request(uuid, uuid, uuid, date, date, text, text) to service_role;

create or replace function public.transition_rental_request(
  p_actor_id uuid,
  p_request_id uuid,
  p_status text,
  p_rejection_reason text default ''
) returns setof public.rental_requests
language plpgsql security definer set search_path = '' as $$
declare
  v_actor public.profiles%rowtype;
  v_request public.rental_requests%rowtype;
begin
  select * into v_actor from public.profiles where id = p_actor_id;
  if not found or v_actor.is_suspended
    or v_actor.role not in ('renter', 'owner') then
    raise exception using errcode = 'P0001', message = 'participant_required';
  end if;

  select * into v_request from public.rental_requests
    where id = p_request_id for update;
  if not found then
    raise exception using errcode = 'P0001', message = 'request_not_found';
  end if;

  if exists (
    select 1 from public.profiles p
    where p.id in (v_request.renter_id, v_request.owner_id)
      and (p.is_suspended or p.role not in ('renter', 'owner'))
  ) then
    raise exception using errcode = 'P0001', message = 'participant_required';
  end if;

  if p_status in ('approved', 'rejected', 'active', 'completed') then
    if v_request.owner_id <> p_actor_id then
      raise exception using errcode = 'P0001', message = 'request_not_found';
    end if;
  elsif p_status = 'return_requested' then
    if v_request.renter_id <> p_actor_id then
      raise exception using errcode = 'P0001', message = 'request_not_found';
    end if;
  else
    raise exception using errcode = 'P0001', message = 'unsupported_status';
  end if;

  if p_status = 'approved' then
    if v_request.status <> 'pending' then
      raise exception using errcode = 'P0001', message = 'invalid_transition';
    end if;
    perform 1 from public.items where id = v_request.item_id for update;
    if exists (
      select 1 from public.rental_requests r
      where r.item_id = v_request.item_id and r.id <> v_request.id
        and r.status in ('approved', 'active', 'return_requested')
        and r.start_date <= v_request.end_date
        and r.end_date >= v_request.start_date
    ) then
      raise exception using errcode = 'P0001', message = 'date_conflict';
    end if;
    return query update public.rental_requests
      set status = 'approved', approved_at = now(), rejection_reason = ''
      where id = p_request_id returning *;
  elsif p_status = 'rejected' then
    if v_request.status <> 'pending' then
      raise exception using errcode = 'P0001', message = 'invalid_transition';
    end if;
    if char_length(btrim(coalesce(p_rejection_reason, ''))) > 500 then
      raise exception using errcode = 'P0001', message = 'invalid_rejection_reason';
    end if;
    return query update public.rental_requests
      set status = 'rejected', rejected_at = now(),
          rejection_reason = btrim(coalesce(p_rejection_reason, ''))
      where id = p_request_id returning *;
  elsif p_status = 'active' then
    if v_request.status <> 'approved' then
      raise exception using errcode = 'P0001', message = 'invalid_transition';
    end if;
    return query update public.rental_requests
      set status = 'active', started_at = now()
      where id = p_request_id returning *;
  elsif p_status = 'return_requested' then
    if v_request.status <> 'active' then
      raise exception using errcode = 'P0001', message = 'invalid_transition';
    end if;
    return query update public.rental_requests
      set status = 'return_requested', return_requested_at = now()
      where id = p_request_id returning *;
  elsif p_status = 'completed' then
    if v_request.status <> 'return_requested' then
      raise exception using errcode = 'P0001', message = 'invalid_transition';
    end if;
    return query update public.rental_requests
      set status = 'completed', completed_at = now()
      where id = p_request_id returning *;
  end if;
end;
$$;

revoke all on function public.transition_rental_request(uuid, uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.transition_rental_request(uuid, uuid, text, text)
  to service_role;


create or replace function public.create_rental_review(
  p_renter_id uuid,
  p_rental_request_id uuid,
  p_rating integer,
  p_comment text default ''
) returns setof public.reviews
language plpgsql security definer set search_path = '' as $$
declare
  v_renter public.profiles%rowtype;
  v_owner public.profiles%rowtype;
  v_request public.rental_requests%rowtype;
begin
  select * into v_renter from public.profiles where id = p_renter_id;
  if not found or v_renter.role not in ('renter', 'owner') or v_renter.is_suspended then
    raise exception using errcode = 'P0001', message = 'renter_required';
  end if;

  select * into v_request from public.rental_requests
    where id = p_rental_request_id for update;
  if not found or v_request.renter_id <> p_renter_id then
    raise exception using errcode = 'P0001', message = 'rental_not_found';
  end if;
  if v_request.status <> 'completed' then
    raise exception using errcode = 'P0001', message = 'rental_not_completed';
  end if;
  if exists (
    select 1 from public.reviews where rental_request_id = p_rental_request_id
  ) then
    raise exception using errcode = 'P0001', message = 'review_exists';
  end if;
  if p_rating < 1 or p_rating > 5 then
    raise exception using errcode = 'P0001', message = 'invalid_rating';
  end if;
  if char_length(btrim(coalesce(p_comment, ''))) > 300 then
    raise exception using errcode = 'P0001', message = 'invalid_comment';
  end if;

  select * into v_owner from public.profiles where id = v_request.owner_id;
  if not found or v_owner.is_suspended or v_owner.role not in ('renter', 'owner') then
    raise exception using errcode = 'P0001', message = 'renter_required';
  end if;

  return query insert into public.reviews (
    rental_request_id, item_id, renter_id, owner_id,
    renter_name, owner_name, item_name, rating, comment
  ) values (
    v_request.id, v_request.item_id, v_request.renter_id, v_request.owner_id,
    v_request.renter_name, v_owner.name,
    coalesce(v_request.item_snapshot->>'name', 'Rental item'),
    p_rating, btrim(coalesce(p_comment, ''))
  ) returning *;
end;
$$;

revoke all on function public.create_rental_review(uuid, uuid, integer, text)
  from public, anon, authenticated;
grant execute on function public.create_rental_review(uuid, uuid, integer, text)
  to service_role;


commit;
