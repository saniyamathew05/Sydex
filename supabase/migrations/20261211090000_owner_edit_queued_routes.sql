-- Let owners change or remove a queued route before it becomes active.
-- Queued routes start when the salesman (or the owner) finishes the current
-- route. Until then the owner can update which customers are on the route.
-- Only owners of the same company can touch a queued route.

create or replace function public.update_queued_salesman_route(
  p_queue_id uuid,
  p_locations text[],
  p_customer_ids jsonb
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_company_id uuid := public.current_company_id();
begin
  if auth.uid() is null or public.get_my_role() <> 'owner' then
    raise exception 'Only an owner can change a queued route.';
  end if;
  if v_company_id is null then
    raise exception 'Your account is not linked to a company.';
  end if;
  if jsonb_typeof(coalesce(p_customer_ids, '[]'::jsonb)) <> 'array'
     or jsonb_array_length(coalesce(p_customer_ids, '[]'::jsonb)) = 0 then
    raise exception 'A route needs at least one customer.';
  end if;

  update public.salesman_route_queue
  set locations = coalesce(p_locations, '{}'::text[]),
      customer_ids = p_customer_ids
  where id = p_queue_id
    and company_id = v_company_id;

  if not found then
    raise exception 'That queued route has already started or was removed.';
  end if;
end;
$$;

create or replace function public.remove_queued_salesman_route(
  p_queue_id uuid
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_company_id uuid := public.current_company_id();
begin
  if auth.uid() is null or public.get_my_role() <> 'owner' then
    raise exception 'Only an owner can remove a queued route.';
  end if;
  if v_company_id is null then
    raise exception 'Your account is not linked to a company.';
  end if;

  delete from public.salesman_route_queue
  where id = p_queue_id
    and company_id = v_company_id;

  if not found then
    raise exception 'That queued route has already started or was removed.';
  end if;
end;
$$;

revoke all on function public.update_queued_salesman_route(uuid, text[], jsonb) from public, anon;
grant execute on function public.update_queued_salesman_route(uuid, text[], jsonb) to authenticated;
revoke all on function public.remove_queued_salesman_route(uuid) from public, anon;
grant execute on function public.remove_queued_salesman_route(uuid) to authenticated;
