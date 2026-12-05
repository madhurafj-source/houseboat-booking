-- Update 8: agents see the customer price (MRP) and their agent price; bookings remember both.
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to run again.

alter table public.bookings add column if not exists mrp numeric check (mrp is null or mrp >= 0);

-- Older bookings: customers paid the list price; for agent bookings work it back from the agent price.
update public.bookings b set mrp = case when b.source = 'agent'
    then round(b.total / (1 - (select agent_discount_pct from public.settings where id = 1) / 100.0))
    else b.total end
 where b.mrp is null;

drop function if exists public.occupancy(date, date);
drop function if exists public.calendar_prices(date, date);
drop function if exists public.quote_mrp(bigint, text, text, boolean, date);

create function public.quote_mrp(p_boat bigint, p_scope text, p_type text, p_ac boolean, p_date date)
returns numeric language plpgsql stable security definer set search_path = public as $$
declare sc text := p_scope; n int;
begin
  if public.my_role() is null then raise exception 'Please log in.'; end if;
  select rooms into n from public.boats where id = p_boat;
  if n = 1 then sc := 'boat'; end if;
  return public.calc_price(p_boat, p_type, sc, p_ac, p_date, false);
end $$;

create function public.occupancy(p_from date, p_to date)
returns table (boat_id bigint, check_in date, scope text, room_no int, trip_type text, status text, ac boolean, ref text, total numeric, mrp numeric)
language plpgsql security definer set search_path = public as $$
begin
  if public.my_role() is null then raise exception 'Please log in.'; end if;
  perform public.expire_holds();
  return query select b.boat_id, b.check_in, b.scope, b.room_no, b.trip_type, b.status, b.ac,
      case when public.my_role() in ('admin','staff') or b.created_by = auth.uid() then b.ref end,
      case when public.my_role() in ('admin','staff') or b.created_by = auth.uid() then b.total end,
      case when public.my_role() in ('admin','staff') or b.created_by = auth.uid() then b.mrp end
    from public.bookings b
   where b.check_in between p_from and p_to and b.status in ('held','confirmed');
end $$;

create function public.calendar_prices(p_from date, p_to date)
returns table (boat_id bigint, on_date date, trip_type text, scope text, ac boolean, price numeric, mrp numeric)
language plpgsql stable security definer set search_path = public as $$
begin
  if public.my_role() is null then raise exception 'Please log in.'; end if;
  if p_to < p_from or p_to - p_from > 62 then raise exception 'Choose a date range of up to 62 days.'; end if;
  return query
    select x.bid, x.dd, x.tt, x.sc, x.acf, x.pr, x.mr from (
      select bt.id as bid, g.dd::date as dd, tr.tt, sp.sc, ap.acf,
             public.calc_price(bt.id, tr.tt, sp.sc, ap.acf, g.dd::date, public.my_role() = 'agent') as pr,
             public.calc_price(bt.id, tr.tt, sp.sc, ap.acf, g.dd::date, false) as mr
        from public.boats bt
       cross join generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') as g(dd)
       cross join (values ('full'), ('day')) as tr(tt)
       cross join (values ('boat'), ('room')) as sp(sc)
       cross join (values (false), (true)) as ap(acf)
       where bt.active and (ap.acf = false or bt.ac_available) and (sp.sc = 'boat' or bt.rooms > 1)
    ) x where x.pr is not null;
end $$;

create or replace function public.create_booking(
  p_boat bigint, p_scope text, p_room int, p_type text, p_ac boolean, p_date date,
  p_name text, p_phone text, p_email text, p_guests int, p_food text, p_decor text,
  p_notes text, p_payment text, p_method text,
  p_dob date default null, p_anniversary date default null, p_state text default null)
returns public.bookings language plpgsql security definer set search_path = public as $$
declare
  r text := public.my_role();
  b public.boats%rowtype; s public.settings%rowtype; bk public.bookings%rowtype;
  sc text := p_scope; rm int := p_room; total numeric; list_price numeric; paid numeric := 0;
  st text; hold timestamptz;
begin
  if r is null or r not in ('admin','staff','agent') then
    raise exception 'You do not have permission to create bookings.';
  end if;
  if sc not in ('room','boat') then raise exception 'Choose entire boat or single room.'; end if;
  if p_type not in ('full','day') then raise exception 'Choose full time or day cruise.'; end if;
  if p_food not in ('veg','nonveg') then raise exception 'Choose veg or non-veg.'; end if;
  if coalesce(p_decor,'none') not in ('none','birthday','honeymoon','other') then raise exception 'Invalid decoration choice.'; end if;
  if p_name is null or length(trim(p_name)) = 0 then raise exception 'Guest name is required.'; end if;
  if p_phone is null or p_phone !~ '^[0-9+ -]{8,15}$' then raise exception 'Enter a valid phone number.'; end if;
  if p_guests is null or p_guests < 1 then raise exception 'Number of guests must be at least 1.'; end if;
  if p_dob is not null and (p_dob > public.today_ist() or p_dob < date '1900-01-01') then raise exception 'Check the date of birth.'; end if;
  if p_anniversary is not null and (p_anniversary > public.today_ist() or p_anniversary < date '1900-01-01') then raise exception 'Check the anniversary date.'; end if;
  if nullif(trim(coalesce(p_state,'')),'') is not null and not (trim(p_state) = any (public.guest_states())) then raise exception 'Choose a valid state.'; end if;
  if p_payment not in ('full','advance','none') then raise exception 'Invalid payment option.'; end if;
  if p_payment <> 'none' and coalesce(p_method,'') not in ('cash','upi','bank_transfer','payment_link','card','other') then
    raise exception 'Choose how the payment was received.';
  end if;
  if p_date is null or (p_date < public.today_ist() and r <> 'admin') then
    raise exception 'Choose today or a future date.';
  end if;

  -- Lock this boat so two people booking at the same moment are handled one after the other
  select * into b from public.boats where id = p_boat for update;
  if not found or not b.active then raise exception 'This boat is not available.'; end if;
  perform public.expire_holds();

  if b.rooms = 1 then sc := 'boat'; end if;
  if sc = 'boat' then
    rm := null;
    if exists (select 1 from public.bookings
                where boat_id = b.id and check_in = p_date and status in ('held','confirmed')) then
      raise exception 'The entire boat is not available on this date because it, or one of its rooms, is already booked.';
    end if;
  else
    if rm is null or rm < 1 or rm > b.rooms then raise exception 'Choose a valid room number.'; end if;
    if exists (select 1 from public.bookings
                where boat_id = b.id and check_in = p_date and status in ('held','confirmed') and scope = 'boat') then
      raise exception 'The entire boat is already booked on this date.';
    end if;
    if exists (select 1 from public.bookings
                where boat_id = b.id and check_in = p_date and status in ('held','confirmed') and room_no = rm) then
      raise exception 'Room % is already booked on this date.', rm;
    end if;
  end if;
  if p_ac and not b.ac_available then raise exception 'This boat does not have AC.'; end if;

  total := public.calc_price(b.id, p_type, sc, p_ac, p_date, r = 'agent');
  if total is null then raise exception 'No price has been set for this option and date, so it cannot be booked.'; end if;
  list_price := public.calc_price(b.id, p_type, sc, p_ac, p_date, false);

  select * into s from public.settings where id = 1;
  if p_payment = 'full' then paid := total;
  elsif p_payment = 'advance' then paid := round(total * s.advance_pct / 100.0);
  end if;
  if paid > 0 then st := 'confirmed'; else st := 'held'; hold := now() + make_interval(mins => s.hold_minutes); end if;

  insert into public.bookings (ref, boat_id, scope, room_no, trip_type, ac, check_in, guest_name, phone, email,
      guest_dob, guest_anniversary, guest_state, guests, food, decoration, notes, total, mrp, paid, status, hold_expires_at, source, created_by, created_by_name)
  values ('HB' || nextval('public.booking_ref_seq'), b.id, sc, rm, p_type, coalesce(p_ac,false), p_date,
      trim(p_name), trim(p_phone), nullif(trim(coalesce(p_email,'')),''),
      p_dob, p_anniversary, nullif(trim(coalesce(p_state,'')),''), p_guests, p_food, coalesce(p_decor,'none'),
      nullif(trim(coalesce(p_notes,'')),''), total, list_price, paid, st, hold, r, auth.uid(),
      (select coalesce(full_name, email) from public.profiles where id = auth.uid()))
  returning * into bk;

  if paid > 0 then
    insert into public.payments (booking_id, amount, method, recorded_by) values (bk.id, paid, p_method, auth.uid());
  end if;
  return bk;
end $$;

revoke execute on function public.quote_mrp(bigint, text, text, boolean, date) from public, anon, authenticated;
revoke execute on function public.occupancy(date, date) from public, anon, authenticated;
revoke execute on function public.calendar_prices(date, date) from public, anon, authenticated;
grant execute on function public.quote_mrp(bigint, text, text, boolean, date) to authenticated;
grant execute on function public.occupancy(date, date) to authenticated;
grant execute on function public.calendar_prices(date, date) to authenticated;

notify pgrst, 'reload schema';
