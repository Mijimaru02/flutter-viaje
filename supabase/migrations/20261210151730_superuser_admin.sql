create or replace function private.is_superuser()
returns boolean
language sql stable
set search_path = ''
as $$
  select coalesce(
    (select auth.jwt() -> 'app_metadata' ->> 'role') = 'superuser',
    false
  );
$$;
revoke all on function private.is_superuser() from public, anon, authenticated;
grant execute on function private.is_superuser() to authenticated;

create or replace function private.is_trip_member(p_trip_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select (select private.is_superuser()) or exists (
    select 1 from public.trip_members m
    where m.trip_id = p_trip_id and m.user_id = (select auth.uid())
  );
$$;

create or replace function private.is_trip_owner(p_trip_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select (select private.is_superuser()) or exists (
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
  select (select private.is_superuser()) or exists (
    select 1
    from public.trip_members m
    join public.trips t on t.id = m.trip_id
    where m.trip_id = p_trip_id
      and m.user_id = (select auth.uid())
      and m.role in ('propietario', 'editor')
      and t.archived_at is null
  );
$$;

create policy "Superusers read all profiles"
  on public.profiles for select to authenticated
  using ((select private.is_superuser()));
create policy "Superusers update all profiles"
  on public.profiles for update to authenticated
  using ((select private.is_superuser()))
  with check ((select private.is_superuser()));

create policy "Superusers read all trips"
  on public.trips for select to authenticated
  using ((select private.is_superuser()));
create policy "Superusers update all trips"
  on public.trips for update to authenticated
  using ((select private.is_superuser()))
  with check ((select private.is_superuser()));

alter table public.activities
  drop constraint activities_trip_id_created_by_fkey;
alter table public.expenses
  drop constraint expenses_trip_id_created_by_fkey;
alter table public.trip_documents
  drop constraint trip_documents_trip_id_created_by_fkey;