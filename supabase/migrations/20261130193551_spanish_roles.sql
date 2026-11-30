drop trigger if exists trip_members_prevent_identity_change on public.trip_members;

alter table public.trip_members
  drop constraint if exists trip_members_role_check;

alter table public.trip_invitations
  drop constraint if exists trip_invitations_role_check;

update public.trip_members
set role = case role
  when 'owner' then 'propietario'
  when 'editor' then 'editor'
  when 'reader' then 'lector'
  else role
end;

update public.trip_invitations
set role = case role
  when 'editor' then 'editor'
  when 'reader' then 'lector'
  else role
end;

alter table public.trip_members
  add constraint trip_members_role_check
  check (role in ('propietario', 'editor', 'lector'));

alter table public.trip_invitations
  add constraint trip_invitations_role_check
  check (role in ('editor', 'lector'));

drop index if exists public.trip_members_one_owner;

create unique index trip_members_one_owner
  on public.trip_members(trip_id) where role = 'propietario';

create or replace function public.prevent_membership_identity_change()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.trip_id <> old.trip_id or new.user_id <> old.user_id then
    raise exception 'La identidad de una membresía no se puede cambiar';
  end if;
  if old.role = 'propietario' then
    raise exception 'No se puede cambiar el rol del propietario';
  end if;
  if new.role not in ('editor', 'lector') then
    raise exception 'Rol de miembro no válido';
  end if;
  return new;
end;
$$;

create or replace function private.is_trip_owner(p_trip_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.trip_members m
    where m.trip_id = p_trip_id
      and m.user_id = (select auth.uid())
      and m.role = 'propietario'
  );
$$;

create or replace function private.can_write_trip(p_trip_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.trip_members m
    join public.trips t on t.id = m.trip_id
    where m.trip_id = p_trip_id
      and m.user_id = (select auth.uid())
      and m.role in ('propietario', 'editor')
      and t.archived_at is null
  );
$$;

create or replace function private.create_trip_invitation_core(
  p_trip_id uuid,
  p_email text,
  p_role text
)
returns table(token text, expires_at timestamptz)
language plpgsql security definer
set search_path = ''
as $$
declare
  raw_token text;
  invite_expiry timestamptz := now() + interval '7 days';
begin
  if not private.is_trip_owner(p_trip_id) then
    raise exception 'Solo el propietario puede invitar miembros';
  end if;
  if not private.can_write_trip(p_trip_id) then
    raise exception 'No se pueden crear invitaciones en un viaje archivado';
  end if;
  if p_role not in ('editor', 'lector') or position('@' in trim(p_email)) < 2 then
    raise exception 'Correo o rol de invitación no válido';
  end if;
  raw_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.trip_invitations(
    trip_id, email, role, token_hash, expires_at, created_by
  )
  values (
    p_trip_id, lower(trim(p_email)), p_role,
    extensions.digest(convert_to(raw_token, 'UTF8'), 'sha256'),
    invite_expiry, (select auth.uid())
  );
  return query select raw_token, invite_expiry;
end;
$$;

create trigger trip_members_prevent_identity_change
  before update on public.trip_members
  for each row execute function public.prevent_membership_identity_change();

drop policy if exists "Owners change member roles" on public.trip_members;

create policy "Owners change member roles"
  on public.trip_members for update to authenticated
  using (private.is_trip_owner(trip_id) and private.can_write_trip(trip_id))
  with check (
    private.is_trip_owner(trip_id)
    and private.can_write_trip(trip_id)
    and role in ('editor', 'lector')
  );
