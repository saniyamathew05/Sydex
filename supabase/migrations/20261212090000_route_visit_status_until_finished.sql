-- Keep each customer's Visited / Pending / Refused status for the whole
-- route, until the route is finished (by the salesman or the owner), instead
-- of resetting it every day.
--
-- 1. Each route assignment row remembers when its route started.
-- 2. Each visit status remembers when it was last recorded.
-- The app shows statuses recorded since the active route started.
-- Additive only: no rows are deleted and older app versions keep working.

alter table public.salesman_daily_route_selections
  add column if not exists route_started_at timestamptz;

alter table public.salesman_customer_daily_status
  add column if not exists recorded_at timestamptz not null default now();

update public.salesman_customer_daily_status
set recorded_at = created_at
where recorded_at is distinct from created_at
  and created_at is not null;

-- Backfill: rows that repeat the previous row's customers belong to the same
-- route and share its start; every other row starts a new route.
with ordered as (
  select
    id,
    salesman_id,
    route_date,
    created_at,
    customer_ids,
    lag(customer_ids) over (partition by salesman_id order by route_date) as previous_ids
  from public.salesman_daily_route_selections
),
marked as (
  select
    id,
    salesman_id,
    created_at,
    sum(case when previous_ids is not distinct from customer_ids then 0 else 1 end)
      over (partition by salesman_id order by route_date rows unbounded preceding) as route_group
  from ordered
),
starts as (
  select id, min(created_at) over (partition by salesman_id, route_group) as started
  from marked
)
update public.salesman_daily_route_selections as selection
set route_started_at = starts.started
from starts
where selection.id = starts.id
  and selection.route_started_at is null;

-- A new row written by the app (for example the owner adding a customer to a
-- salesman's route on a later day) continues the salesman's current route.
-- The route functions below set route_started_at themselves for new routes.
create or replace function public.carry_route_started_at()
returns trigger
language plpgsql
set search_path to ''
as $$
begin
  if new.route_started_at is null then
    select previous.route_started_at into new.route_started_at
    from public.salesman_daily_route_selections as previous
    where previous.salesman_id = new.salesman_id
      and previous.route_date < new.route_date
      and jsonb_array_length(coalesce(previous.customer_ids, '[]'::jsonb)) > 0
    order by previous.route_date desc
    limit 1;
    if new.route_started_at is null then
      new.route_started_at := now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists carry_route_started_at on public.salesman_daily_route_selections;
create trigger carry_route_started_at
  before insert on public.salesman_daily_route_selections
  for each row execute function public.carry_route_started_at();

-- Visits: remember when a status was last recorded.
create or replace function public.record_salesman_customer_status(p_customer_id uuid, p_status text, p_latitude double precision, p_longitude double precision, p_accuracy_meters double precision DEFAULT NULL::double precision, p_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_company_id uuid;
  v_status_id uuid;
  v_status_date date := timezone('Asia/Kolkata', now())::date;
begin
  if v_user_id is null then
    raise exception 'You must be signed in.';
  end if;

  select profile.company_id into v_company_id
  from public.profiles as profile
  where profile.id = v_user_id and lower(btrim(profile.role)) = 'salesman';

  if v_company_id is null then
    raise exception 'Only a Marketing Executive linked to a company can record a customer visit.';
  end if;
  if p_status is null or p_status not in ('paid', 'rejected') then
    raise exception 'Invalid visit status.';
  end if;
  if (p_latitude is null) <> (p_longitude is null) then
    raise exception 'Latitude and longitude must both be provided.';
  end if;
  if p_latitude is not null and (p_latitude < -90 or p_latitude > 90 or p_longitude < -180 or p_longitude > 180) then
    raise exception 'Visit coordinates are outside the valid range.';
  end if;
  if not exists (
    select 1 from public.customers as customer
    where customer.id = p_customer_id
      and customer.company_id = v_company_id
      and customer.is_active = true
  ) then
    raise exception 'Customer not found in your company.';
  end if;

  insert into public.salesman_customer_daily_status
    (customer_id, company_id, status_date, status, entered_by, note, recorded_at)
  values
    (p_customer_id, v_company_id, v_status_date, p_status, v_user_id, nullif(btrim(p_note), ''), now())
  on conflict (customer_id, status_date, entered_by) do update
    set company_id = excluded.company_id,
        status = excluded.status,
        note = excluded.note,
        recorded_at = now()
  returning id into v_status_id;

  if p_latitude is not null then
    update public.customers
    set latitude = p_latitude, longitude = p_longitude
    where id = p_customer_id and company_id = v_company_id;

    insert into public.salesman_visit_audit
      (status_id, latitude, longitude, accuracy_meters, captured_at)
    values (v_status_id, p_latitude, p_longitude, p_accuracy_meters, now())
    on conflict (status_id) do update
      set latitude = excluded.latitude,
          longitude = excluded.longitude,
          accuracy_meters = excluded.accuracy_meters,
          captured_at = excluded.captured_at;
  end if;

  return jsonb_build_object('id', v_status_id, 'status', p_status, 'latitude', p_latitude, 'longitude', p_longitude);
end;
$function$;

-- Finishing a route (salesman or owner) starts the next queued route now.
create or replace function public.activate_next_salesman_route(p_salesman_id uuid, p_allow_owner boolean DEFAULT false)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_company_id uuid := public.current_company_id();
  v_next public.salesman_route_queue%rowtype;
  v_today date := timezone('Asia/Kolkata', now())::date;
begin
  if auth.uid() is null then
    raise exception 'You must be logged in.';
  end if;
  if p_allow_owner then
    if public.get_my_role() <> 'owner' then
      raise exception 'Only an owner can remove another salesman route.';
    end if;
  elsif auth.uid() <> p_salesman_id or public.get_my_role() <> 'salesman' then
    raise exception 'You can only finish your own route.';
  end if;
  if v_company_id is null then
    raise exception 'Your account is not linked to a company.';
  end if;
  if not exists (
    select 1 from public.company_members
    where company_id = v_company_id and user_id = p_salesman_id and role = 'salesman'
  ) then
    raise exception 'The selected user is not a salesman in this business.';
  end if;

  select * into v_next
  from public.salesman_route_queue
  where company_id = v_company_id and salesman_id = p_salesman_id
  order by created_at, id
  limit 1
  for update skip locked;

  if found then
    insert into public.salesman_daily_route_selections (
      company_id, salesman_id, route_date, locations, customer_ids, route_started_at
    ) values (
      v_company_id, p_salesman_id, v_today, v_next.locations, v_next.customer_ids, now()
    ) on conflict (salesman_id, route_date) do update
    set company_id = excluded.company_id,
        locations = excluded.locations,
        customer_ids = excluded.customer_ids,
        route_started_at = excluded.route_started_at,
        updated_at = now();

    delete from public.salesman_route_queue
    where company_id = v_company_id
      and salesman_id = p_salesman_id
      and customer_ids = v_next.customer_ids
      and locations = v_next.locations;
    return 'next_route_activated';
  end if;

  insert into public.salesman_daily_route_selections (
    company_id, salesman_id, route_date, locations, customer_ids, route_started_at
  ) values (
    v_company_id, p_salesman_id, v_today, '{}'::text[], '[]'::jsonb, now()
  ) on conflict (salesman_id, route_date) do update
  set company_id = excluded.company_id,
      locations = excluded.locations,
      customer_ids = excluded.customer_ids,
      route_started_at = excluded.route_started_at,
      updated_at = now();
  return 'route_finished';
end;
$function$;

-- Assigning a route to a salesman with no active route starts it now.
create or replace function public.queue_or_assign_salesman_route(p_salesman_id uuid, p_locations text[], p_customer_ids jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_company_id uuid := public.current_company_id();
  v_active public.salesman_daily_route_selections%rowtype;
  v_today date := timezone('Asia/Kolkata', now())::date;
begin
  if auth.uid() is null or public.get_my_role() <> 'owner' then
    raise exception 'Only an owner can assign routes.';
  end if;
  if v_company_id is null then
    raise exception 'Your account is not linked to a company.';
  end if;
  if p_salesman_id is null or jsonb_typeof(coalesce(p_customer_ids, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_customer_ids, '[]'::jsonb)) = 0 then
    raise exception 'A route needs at least one customer.';
  end if;
  if not exists (
    select 1 from public.company_members
    where company_id = v_company_id and user_id = p_salesman_id and role = 'salesman'
  ) then
    raise exception 'The selected user is not a salesman in this business.';
  end if;

  select * into v_active
  from public.salesman_daily_route_selections
  where company_id = v_company_id
    and salesman_id = p_salesman_id
    and route_date <= v_today
  order by route_date desc
  limit 1
  for update;

  if found and jsonb_array_length(coalesce(v_active.customer_ids, '[]'::jsonb)) > 0 then
    if not exists (
      select 1
      from public.salesman_route_queue q
      where q.company_id = v_company_id
        and q.salesman_id = p_salesman_id
        and q.customer_ids = p_customer_ids
        and q.locations = coalesce(p_locations, '{}'::text[])
    ) then
      insert into public.salesman_route_queue (
        company_id, salesman_id, locations, customer_ids, queued_by
      ) values (
        v_company_id, p_salesman_id, coalesce(p_locations, '{}'::text[]),
        p_customer_ids, auth.uid()
      );
    end if;
    return 'queued';
  end if;

  insert into public.salesman_daily_route_selections (
    company_id, salesman_id, route_date, locations, customer_ids, route_started_at
  ) values (
    v_company_id, p_salesman_id, v_today, coalesce(p_locations, '{}'::text[]), p_customer_ids, now()
  ) on conflict (salesman_id, route_date) do update
  set company_id = excluded.company_id,
      locations = excluded.locations,
      customer_ids = excluded.customer_ids,
      route_started_at = excluded.route_started_at,
      updated_at = now();
  return 'active';
end;
$function$;
