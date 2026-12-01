create table public.stripe_accounts (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  stripe_account_id text not null unique,
  created_at timestamptz not null default now()
);
alter table public.stripe_accounts enable row level security;
revoke all on public.stripe_accounts from anon, authenticated;
grant all on public.stripe_accounts to service_role;

create table public.trip_settlements (
  id uuid primary key default gen_random_uuid(),
  trip_id uuid not null references public.trips(id) on delete cascade,
  payer_id uuid not null,
  recipient_id uuid not null,
  amount_cents integer not null check (amount_cents > 0),
  status text not null check (
    status in ('pending', 'payment_received', 'transferred', 'failed', 'expired')
  ),
  stripe_checkout_session_id text unique,
  stripe_payment_intent_id text unique,
  stripe_transfer_id text unique,
  expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  completed_at timestamptz,
  check (payer_id <> recipient_id),
  unique (id, trip_id),
  foreign key (trip_id, payer_id)
    references public.trip_members(trip_id, user_id),
  foreign key (trip_id, recipient_id)
    references public.trip_members(trip_id, user_id)
);
create index trip_settlements_trip_created
  on public.trip_settlements(trip_id, created_at desc);
create unique index trip_settlements_one_open_pair
  on public.trip_settlements(trip_id, payer_id, recipient_id)
  where status in ('pending', 'payment_received');

create or replace function private.prevent_expense_changes_during_settlement()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_trip_id uuid;
begin
  if tg_op = 'DELETE' then
    target_trip_id := old.trip_id;
  else
    target_trip_id := new.trip_id;
  end if;

  if exists (
    select 1
    from public.trip_settlements s
    where s.trip_id = target_trip_id
      and (
        s.status = 'payment_received'
        or (s.status = 'pending' and s.expires_at > now())
      )
  ) then
    raise exception 'Espera a que termine el pago antes de modificar los gastos';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;
create trigger expenses_guard_open_settlement
  before insert or update or delete on public.expenses
  for each row execute function private.prevent_expense_changes_during_settlement();
create trigger expense_splits_guard_open_settlement
  before insert or update or delete on public.expense_splits
  for each row execute function private.prevent_expense_changes_during_settlement();
revoke all on function private.prevent_expense_changes_during_settlement()
  from public, anon, authenticated;

alter table public.trip_settlements enable row level security;
create policy "Trip members read settlements"
  on public.trip_settlements for select to authenticated
  using (private.is_trip_member(trip_id));
revoke all on public.trip_settlements from anon, authenticated;
grant select on public.trip_settlements to authenticated;
grant all on public.trip_settlements to service_role;

create or replace function public.reserve_trip_settlement(
  p_trip_id uuid,
  p_payer_id uuid,
  p_recipient_id uuid
)
returns table(
  settlement_id uuid,
  amount_cents integer,
  settlement_status text,
  checkout_session_id text,
  reservation_expires_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  trip_archived_at timestamptz;
  payer_balance bigint;
  recipient_balance bigint;
  reserved_amount integer;
  existing public.trip_settlements%rowtype;
begin
  if p_payer_id = p_recipient_id then
    raise exception 'No puedes pagarte a ti mismo';
  end if;

  select t.archived_at into trip_archived_at
  from public.trips t
  where t.id = p_trip_id
  for update;
  if not found or trip_archived_at is not null then
    raise exception 'El viaje no existe o está archivado';
  end if;

  if not exists (
    select 1 from public.trip_members m
    where m.trip_id = p_trip_id and m.user_id = p_payer_id
  ) or not exists (
    select 1 from public.trip_members m
    where m.trip_id = p_trip_id and m.user_id = p_recipient_id
  ) then
    raise exception 'Ambos viajeros deben pertenecer al viaje';
  end if;

  update public.trip_settlements s
  set status = 'expired', updated_at = now()
  where s.trip_id = p_trip_id
    and s.status = 'pending'
    and s.expires_at <= now();

  select s.* into existing
  from public.trip_settlements s
  where s.trip_id = p_trip_id
    and s.payer_id = p_payer_id
    and s.recipient_id = p_recipient_id
    and s.status in ('pending', 'payment_received')
  order by s.created_at desc
  limit 1
  for update;
  if found then
    return query select
      existing.id,
      existing.amount_cents,
      existing.status,
      existing.stripe_checkout_session_id,
      existing.expires_at;
    return;
  end if;

  select
    coalesce((
      select sum(e.amount_cents)::bigint
      from public.expenses e
      where e.trip_id = p_trip_id and e.paid_by = p_payer_id
    ), 0)
    - coalesce((
      select sum(es.amount_cents)::bigint
      from public.expense_splits es
      where es.trip_id = p_trip_id and es.user_id = p_payer_id
    ), 0)
    + coalesce((
      select sum(s.amount_cents)::bigint
      from public.trip_settlements s
      where s.trip_id = p_trip_id
        and s.payer_id = p_payer_id
        and (
          s.status in ('payment_received', 'transferred')
          or (s.status = 'pending' and s.expires_at > now())
        )
    ), 0)
    - coalesce((
      select sum(s.amount_cents)::bigint
      from public.trip_settlements s
      where s.trip_id = p_trip_id
        and s.recipient_id = p_payer_id
        and (
          s.status in ('payment_received', 'transferred')
          or (s.status = 'pending' and s.expires_at > now())
        )
    ),  0)
  into payer_balance;

  select
    coalesce((
      select sum(e.amount_cents)::bigint
      from public.expenses e
      where e.trip_id = p_trip_id and e.paid_by = p_recipient_id
    ), 0)
    - coalesce((
      select sum(es.amount_cents)::bigint
      from public.expense_splits es
      where es.trip_id = p_trip_id and es.user_id = p_recipient_id
    ), 0)
    + coalesce((
      select sum(s.amount_cents)::bigint
      from public.trip_settlements s
      where s.trip_id = p_trip_id
        and s.payer_id = p_recipient_id
        and (
          s.status in ('payment_received', 'transferred')
          or (s.status = 'pending' and s.expires_at > now())
        )
    ), 0)
    - coalesce((
      select sum(s.amount_cents)::bigint
      from public.trip_settlements s
      where s.trip_id = p_trip_id
        and s.recipient_id = p_recipient_id
        and (
          s.status in ('payment_received', 'transferred')
          or (s.status = 'pending' and s.expires_at > now())
        )
    ), 0)
  into recipient_balance;

  if payer_balance >= 0 or recipient_balance <= 0 then
    raise exception 'No existe una deuda pendiente entre esos viajeros';
  end if;

  reserved_amount := least(-payer_balance, recipient_balance)::integer;
  insert into public.trip_settlements(
    trip_id, payer_id, recipient_id, amount_cents, status, expires_at
  )
  values (
    p_trip_id, p_payer_id, p_recipient_id, reserved_amount,
    'pending', now() + interval '60 minutes'
  )
  returning id, amount_cents, status, stripe_checkout_session_id, expires_at
  into settlement_id, amount_cents, settlement_status,
    checkout_session_id, reservation_expires_at;

  return next;
end;
$$;

revoke all on function public.reserve_trip_settlement(uuid, uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.reserve_trip_settlement(uuid, uuid, uuid)
  to service_role;