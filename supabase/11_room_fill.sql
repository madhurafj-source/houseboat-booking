-- 11: single rooms fill a partly booked boat first.
-- Run once in the Supabase SQL Editor. Safe to run again.
alter table public.settings add column if not exists fill_rooms_first boolean not null default true;

create or replace function public.fill_other_boat(p_boat bigint, p_date date)
returns text language sql stable security definer set search_path = public as $$
  select o.name
    from public.boats o
    cross join lateral (
      select count(*) filter (where k.scope = 'room') as rooms_taken, coalesce(bool_or(k.scope = 'boat'), false) as whole
        from public.bookings k
       where k.boat_id = o.id and k.check_in = p_date
         and (k.status = 'confirmed' or (k.status = 'held' and k.hold_expires_at > now()))
    ) x
   where (select fill_rooms_first from public.settings where id = 1)
     and o.active and o.rooms > 1 and o.id <> p_boat
     and (select rooms > 1 from public.boats where id = p_boat)
     and not x.whole and x.rooms_taken between 1 and o.rooms - 1
     and not exists (select 1 from public.bookings k where k.boat_id = p_boat and k.check_in = p_date
                       and (k.status = 'confirmed' or (k.status = 'held' and k.hold_expires_at > now())))
   order by x.rooms_taken desc, o.id
   limit 1;
$$;

drop function if exists public.boat_month(bigint, date, date);
create function public.boat_month(p_boat bigint, p_from date, p_to date)
returns table (on_date date, whole_free boolean, free_rooms int, fill_other boolean, prices jsonb)
language plpgsql stable security definer set search_path = public as $$
declare n int; ac boolean;
begin
  if p_to < p_from or p_to - p_from > 62 then raise exception 'Choose a date range of up to 62 days.'; end if;
  select rooms, ac_available into n, ac from public.boats where id = p_boat and active;
  if n is null then return; end if;
  return query
    select g.dd::date,
           (not x.boat_taken) and x.rooms_taken = 0,
           case when x.boat_taken then 0 else n - x.rooms_taken end,
           public.fill_other_boat(p_boat, g.dd::date) is not null,
           jsonb_strip_nulls(jsonb_build_object(
             'full_boat_non', public.calc_price(p_boat, 'full', 'boat', false, g.dd::date, false),
             'day_boat_non',  public.calc_price(p_boat, 'day',  'boat', false, g.dd::date, false),
             'full_room_non', case when n > 1 then public.calc_price(p_boat, 'full', 'room', false, g.dd::date, false) end,
             'day_room_non',  case when n > 1 then public.calc_price(p_boat, 'day',  'room', false, g.dd::date, false) end,
             'full_boat_ac',  case when ac then public.calc_price(p_boat, 'full', 'boat', true, g.dd::date, false) end,
             'day_boat_ac',   case when ac then public.calc_price(p_boat, 'day',  'boat', true, g.dd::date, false) end,
             'full_room_ac',  case when ac and n > 1 then public.calc_price(p_boat, 'full', 'room', true, g.dd::date, false) end,
             'day_room_ac',   case when ac and n > 1 then public.calc_price(p_boat, 'day',  'room', true, g.dd::date, false) end))
      from generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') as g(dd)
     cross join lateral (
       select coalesce(bool_or(k.scope = 'boat'), false) as boat_taken,
              count(*) filter (where k.scope = 'room')::int as rooms_taken
         from public.bookings k
        where k.boat_id = p_boat and k.check_in = g.dd::date
          and (k.status = 'confirmed' or (k.status = 'held' and k.hold_expires_at > now()))
     ) x;
end $$;

create or replace function public.create_online_booking(
  p_boat bigint, p_scope text, p_type text, p_ac boolean, p_date date,
  p_name text, p_phone text, p_email text, p_guests int, p_food text, p_decor text,
  p_notes text, p_state text, p_pay text)
returns table (booking_id bigint, ref text, total numeric, amount_due numeric, hold_expires_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare
  b public.boats%rowtype; s public.settings%rowtype; bk public.bookings%rowtype;
  sc text := p_scope; rm int; price numeric; due numeric; hold timestamptz;
begin
  if sc not in ('room','boat') then raise exception 'Choose entire boat or single room.'; end if;
  if p_type not in ('full','day') then raise exception 'Choose overnight or day cruise.'; end if;
  if p_food not in ('veg','nonveg') then raise exception 'Choose veg or non-veg.'; end if;
  if coalesce(p_decor,'none') not in ('none','birthday','honeymoon','other') then raise exception 'Invalid decoration choice.'; end if;
  if p_name is null or length(trim(p_name)) = 0 or length(trim(p_name)) > 80 then raise exception 'Enter your name.'; end if;
  if p_phone is null or p_phone !~ '^[0-9+ -]{8,15}$' then raise exception 'Enter a valid phone number.'; end if;
  if nullif(trim(coalesce(p_email,'')),'') is not null and p_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]+$' then raise exception 'Enter a valid email address.'; end if;
  if p_guests is null or p_guests < 1 or p_guests > 60 then raise exception 'Check the number of guests.'; end if;
  if nullif(trim(coalesce(p_state,'')),'') is not null and not (trim(p_state) = any (public.guest_states())) then raise exception 'Choose a valid state.'; end if;
  if p_pay not in ('advance','full') then raise exception 'Choose advance or full payment.'; end if;
  if p_date is null or p_date < public.today_ist() then raise exception 'Choose today or a future date.'; end if;
  if p_date = public.today_ist() and extract(hour from (now() at time zone 'Asia/Kolkata')) >= 10 then
    raise exception 'Booking for today closed at 10 AM. Please call us.';
  end if;
  if (select count(*) from public.bookings x where x.source = 'online' and x.phone = trim(p_phone)
        and x.status = 'held' and x.hold_expires_at > now()) >= 2 then
    raise exception 'You already have bookings waiting for payment. Finish those or wait a few minutes.';
  end if;

  select * into b from public.boats where id = p_boat for update;
  if not found or not b.active then raise exception 'This boat is not available.'; end if;
  if b.rooms = 1 then sc := 'boat'; end if;
  if p_ac and not b.ac_available then raise exception 'This boat does not have AC.'; end if;
  perform public.expire_holds();

  if sc = 'boat' then
    if exists (select 1 from public.bookings x where x.boat_id = b.id and x.check_in = p_date and x.status in ('held','confirmed')) then
      raise exception 'This boat is no longer free on that date.';
    end if;
  else
    if exists (select 1 from public.bookings x where x.boat_id = b.id and x.check_in = p_date and x.status in ('held','confirmed') and x.scope = 'boat') then
      raise exception 'This boat is no longer free on that date.';
    end if;
    select g into rm from generate_series(1, b.rooms) g
     where not exists (select 1 from public.bookings x where x.boat_id = b.id and x.check_in = p_date
                         and x.status in ('held','confirmed') and x.room_no = g)
     order by g limit 1;
    if rm is null then raise exception 'No room is free on that date.'; end if;
    if public.fill_other_boat(b.id, p_date) is not null then
      raise exception 'Single rooms on that date are being booked on % first. Please choose that boat or another date.', public.fill_other_boat(b.id, p_date);
    end if;
  end if;

  price := public.calc_price(b.id, p_type, sc, p_ac, p_date, false);
  if price is null then raise exception 'This option is not on sale for that date.'; end if;
  select * into s from public.settings where id = 1;
  due := case when p_pay = 'full' then price else round(price * s.advance_pct / 100.0) end;
  hold := now() + make_interval(mins => least(s.hold_minutes, 30));

  begin
    insert into public.bookings (ref, boat_id, scope, room_no, trip_type, ac, check_in, guest_name, phone, email,
        guest_state, guests, food, decoration, notes, total, mrp, paid, status, hold_expires_at, source, created_by, created_by_name)
    values ('HB' || nextval('public.booking_ref_seq'), b.id, sc, rm, p_type, coalesce(p_ac,false), p_date,
        trim(p_name), trim(p_phone), nullif(trim(coalesce(p_email,'')),''),
        nullif(trim(coalesce(p_state,'')),''), p_guests, p_food, coalesce(p_decor,'none'),
        nullif(trim(coalesce(p_notes,'')),''), price, price, 0, 'held', hold, 'online', null, 'Website')
    returning * into bk;
  exception when unique_violation then
    raise exception 'This was just booked by someone else. Please choose another date.';
  end;
  return query select bk.id, bk.ref, bk.total, due, bk.hold_expires_at;
end $$;

revoke execute on function public.boat_month(bigint, date, date) from public, anon, authenticated;
grant execute on function public.boat_month(bigint, date, date) to anon, authenticated;
revoke execute on function public.fill_other_boat(bigint, date) from public, anon;
grant execute on function public.fill_other_boat(bigint, date) to authenticated;
revoke execute on function public.create_online_booking(bigint, text, text, boolean, date, text, text, text, int, text, text, text, text, text) from public, anon, authenticated;
grant execute on function public.create_online_booking(bigint, text, text, boolean, date, text, text, text, int, text, text, text, text, text) to service_role;
