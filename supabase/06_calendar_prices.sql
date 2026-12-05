-- Update 6: show prices when hovering over the booking calendar.
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to run again.

drop function if exists public.occupancy(date, date);
drop function if exists public.calendar_prices(date, date);

-- Which rooms are taken, for calendars. Admin, staff and agents.
-- No guest details. The booking reference and price are included only for
-- admin and staff, and for an agent's own bookings.
create function public.occupancy(p_from date, p_to date)
returns table (boat_id bigint, check_in date, scope text, room_no int, trip_type text, status text, ac boolean, ref text, total numeric)
language plpgsql security definer set search_path = public as $$
begin
  if public.my_role() is null then raise exception 'Please log in.'; end if;
  perform public.expire_holds();
  return query select b.boat_id, b.check_in, b.scope, b.room_no, b.trip_type, b.status, b.ac,
      case when public.my_role() in ('admin','staff') or b.created_by = auth.uid() then b.ref end,
      case when public.my_role() in ('admin','staff') or b.created_by = auth.uid() then b.total end
    from public.bookings b
   where b.check_in between p_from and p_to and b.status in ('held','confirmed');
end $$;

-- Prices for every active boat and option over a date range (the calendar hover).
-- Agents get agent rates. Options with no price are left out.
create function public.calendar_prices(p_from date, p_to date)
returns table (boat_id bigint, on_date date, trip_type text, scope text, ac boolean, price numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if public.my_role() is null then raise exception 'Please log in.'; end if;
  if p_to < p_from or p_to - p_from > 62 then raise exception 'Choose a date range of up to 62 days.'; end if;
  return query
    select x.bid, x.dd, x.tt, x.sc, x.acf, x.pr from (
      select bt.id as bid, g.dd::date as dd, tr.tt, sp.sc, ap.acf,
             public.calc_price(bt.id, tr.tt, sp.sc, ap.acf, g.dd::date, public.my_role() = 'agent') as pr
        from public.boats bt
       cross join generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') as g(dd)
       cross join (values ('full'), ('day')) as tr(tt)
       cross join (values ('boat'), ('room')) as sp(sc)
       cross join (values (false), (true)) as ap(acf)
       where bt.active and (ap.acf = false or bt.ac_available) and (sp.sc = 'boat' or bt.rooms > 1)
    ) x where x.pr is not null;
end $$;

revoke execute on function public.occupancy(date, date) from public, anon, authenticated;
revoke execute on function public.calendar_prices(date, date) from public, anon, authenticated;
grant execute on function public.occupancy(date, date) to authenticated;
grant execute on function public.calendar_prices(date, date) to authenticated;

notify pgrst, 'reload schema';
