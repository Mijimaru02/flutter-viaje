create policy "Owners remove members"
  on public.trip_members for delete to authenticated
  using (
    private.is_trip_owner(trip_id)
    and private.can_write_trip(trip_id)
    and role <> 'propietario'
  );

grant delete on public.trip_members to authenticated;
