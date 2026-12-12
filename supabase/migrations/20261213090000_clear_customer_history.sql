-- Let an owner clear a customer's past records (sales, payments, returns)
-- without changing what the customer owes.
--
-- The customer's balance at the moment of clearing becomes their new opening
-- balance, so a fully paid customer stays at zero and a customer who still
-- owes keeps exactly that amount. Visit marks, routes and the customer
-- itself are not touched. The usual financial audit trail still records each
-- removed entry, so an accidental clear can be traced by support.

create or replace function public.clear_customer_history(p_customer_id uuid)
returns numeric
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_company_id uuid := public.current_company_id();
  v_balance numeric(12,2);
begin
  if auth.uid() is null or public.get_my_role() <> 'owner' then
    raise exception 'Only an owner can clear a customer''s records.';
  end if;
  if v_company_id is null then
    raise exception 'Your account is not linked to a company.';
  end if;

  perform 1
  from public.customers
  where id = p_customer_id and company_id = v_company_id and is_active = true
  for update;
  if not found then
    raise exception 'Customer was not found.';
  end if;

  select round(coalesce(balance.balance, 0), 2) into v_balance
  from public.get_customer_balances() as balance
  where balance.customer_id = p_customer_id;
  v_balance := coalesce(v_balance, 0);

  -- Same rows the balance is calculated from, including older records saved
  -- before entries carried a company. Ledger entries go first because they
  -- point at payments and import batches.
  delete from public.ledger_entries
  where customer_id = p_customer_id
    and (company_id = v_company_id or company_id is null);

  delete from public.payments
  where customer_id = p_customer_id
    and (company_id = v_company_id or company_id is null);

  delete from public.ledger_import_batches
  where customer_id = p_customer_id;

  update public.customers
  set opening_balance = v_balance
  where id = p_customer_id and company_id = v_company_id;

  return v_balance;
end;
$$;

revoke all on function public.clear_customer_history(uuid) from public, anon;
grant execute on function public.clear_customer_history(uuid) to authenticated;
