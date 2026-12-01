create or replace function private.create_trip_core(
  p_title text,
  p_destination text,
  p_start_date date,
  p_end_date date,
  p_description text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_trip_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Se requiere una sesión válida';
  end if;
  if p_end_date < p_start_date then
    raise exception 'La fecha de fin debe ser igual o posterior a la de inicio';
  end if;
  insert into public.trips(title, destination, start_date, end_date, description)
  values (
    trim(p_title),
    trim(p_destination),
    p_start_date,
    p_end_date,
    nullif(trim(p_description), '')
  )
  returning id into new_trip_id;
  insert into public.trip_members(trip_id, user_id, role)
  values (new_trip_id, (select auth.uid()), 'propietario');
  return new_trip_id;
end;
$$;