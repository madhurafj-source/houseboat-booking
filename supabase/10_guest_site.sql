-- Update 10: the guest website (online booking and payment, enquiries).
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to run again.

alter table public.payments drop constraint if exists payments_method_check;
alter table public.payments add constraint payments_method_check
  check (method in ('cash','upi','bank_transfer','payment_link','card','other','razorpay'));

-- =====================================================================
-- Guest website: online orders, enquiries and the public functions
-- =====================================================================

-- Online payments: one row per Razorpay order
create table if not exists public.online_orders (
  id bigint generated always as identity primary key,
  booking_id bigint not null references public.bookings(id),
  razorpay_order_id text not null unique,
  amount numeric not null check (amount > 0),
  status text not null default 'created' check (status in ('created','paid','refund_needed')),
  razorpay_payment_id text unique,
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
alter table public.online_orders enable row level security;   -- no policies: only the server function can use it

-- Questions from the website (shikara, speed boat, tour packages, general)
create table if not exists public.enquiries (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  kind text not null check (kind in ('houseboat','shikara','speedboat','package','general')),
  subject text,
  name text not null check (length(trim(name)) between 1 and 80),
  phone text not null,
  email text,
  travel_date date,
  guests int check (guests is null or guests between 1 and 200),
  message text check (message is null or length(message) <= 1500),
  status text not null default 'new' check (status in ('new','contacted','closed')),
  handled_by text,
  handled_at timestamptz
);
create index if not exists enquiries_phone_idx on public.enquiries (phone, created_at);
alter table public.enquiries enable row level security;
drop policy if exists enquiries_read on public.enquiries;
create policy enquiries_read on public.enquiries for select to authenticated using (public.my_role() in ('admin','staff'));

-- What the website needs to know about the rules
create or replace function public.public_settings()
returns table (advance_pct numeric, hold_minutes int)
language sql stable security definer set search_path = public as $$
  select advance_pct, least(hold_minutes, 30) from public.settings where id = 1;
$$;

-- "From" prices for the boat list (base prices, before weekend and season changes)
create or replace function public.boat_from_prices()
returns table (boat_id bigint, from_boat numeric, from_room numeric)
language sql stable security definer set search_path = public as $$
  select b.id,
         min(p.amount) filter (where p.scope = 'boat' and p.amount > 0),
         min(p.amount) filter (where p.scope = 'room' and p.amount > 0 and b.rooms > 1)
    from public.boats b left join public.price_base p on p.boat_id = b.id
   where b.active group by b.id;
$$;

-- One boat, one date range: who is free and what every option costs (customer prices).
-- Price keys look like full_boat_non, full_room_ac, day_boat_non
create or replace function public.boat_month(p_boat bigint, p_from date, p_to date)
returns table (on_date date, whole_free boolean, free_rooms int, prices jsonb)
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

-- A guest looks up their own booking with the reference and phone number
create or replace function public.lookup_booking(p_ref text, p_phone text)
returns table (ref text, boat_name text, check_in date, scope text, room_no int, trip_type text, ac boolean,
               status text, total numeric, paid numeric, guest_name text, checked_in boolean, checked_out boolean)
language sql stable security definer set search_path = public as $$
  select b.ref, bt.name, b.check_in, b.scope, b.room_no, b.trip_type, b.ac,
         case when b.status = 'held' and b.hold_expires_at < now() then 'expired' else b.status end,
         b.total, b.paid, b.guest_name, b.checked_in_at is not null, b.checked_out_at is not null
    from public.bookings b join public.boats bt on bt.id = b.boat_id
   where upper(b.ref) = upper(trim(p_ref))
     and right(regexp_replace(b.phone, '[^0-9]', '', 'g'), 10) = right(regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g'), 10)
     and length(regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g')) >= 8;
$$;

-- An enquiry from the website
create or replace function public.submit_enquiry(p_kind text, p_subject text, p_name text, p_phone text, p_email text,
                                      p_date date, p_guests int, p_message text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_kind not in ('houseboat','shikara','speedboat','package','general') then raise exception 'Choose what you are asking about.'; end if;
  if p_name is null or length(trim(p_name)) = 0 or length(trim(p_name)) > 80 then raise exception 'Enter your name.'; end if;
  if p_phone is null or p_phone !~ '^[0-9+ -]{8,15}$' then raise exception 'Enter a valid phone number.'; end if;
  if nullif(trim(coalesce(p_email,'')),'') is not null and p_email !~ '^[^\s@]+@[^\s@]+\.[^\s@]+$' then raise exception 'Enter a valid email address.'; end if;
  if p_guests is not null and (p_guests < 1 or p_guests > 200) then raise exception 'Check the number of guests.'; end if;
  if p_date is not null and p_date < public.today_ist() then raise exception 'Choose a date that is not in the past.'; end if;
  if length(coalesce(p_message,'')) > 1500 then raise exception 'The message is too long.'; end if;
  if (select count(*) from public.enquiries where phone = trim(p_phone) and created_at > now() - interval '1 day') >= 5 then
    raise exception 'We already have your enquiries. Please call us instead.';
  end if;
  insert into public.enquiries (kind, subject, name, phone, email, travel_date, guests, message)
  values (p_kind, nullif(trim(coalesce(p_subject,'')),''), trim(p_name), trim(p_phone),
          nullif(trim(coalesce(p_email,'')),''), p_date, p_guests, nullif(trim(coalesce(p_message,'')),''));
end $$;

create or replace function public.set_enquiry_status(p_id bigint, p_status text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.my_role() not in ('admin','staff') then raise exception 'You do not have permission to do this.'; end if;
  if p_status not in ('new','contacted','closed') then raise exception 'Unknown status.'; end if;
  update public.enquiries set status = p_status, handled_by = (select coalesce(full_name, email) from public.profiles where id = auth.uid()), handled_at = now()
   where id = p_id;
  if not found then raise exception 'Enquiry not found.'; end if;
end $$;

-- Hold a boat or room for a guest who is about to pay online. Only the server function can call this.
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

-- Give up a hold when the payment could not be started
create or replace function public.release_online_hold(p_booking bigint)
returns void language sql security definer set search_path = public as $$
  update public.bookings set status = 'cancelled', cancelled_at = now(), cancel_reason = 'Payment not started', hold_expires_at = null
   where id = p_booking and source = 'online' and status = 'held' and paid = 0;
$$;

-- Razorpay says the money arrived: confirm the booking. Safe to call twice.
-- Returns 'paid', or 'refund_needed' if the boat was lost in the meantime.
create or replace function public.confirm_online_payment(p_order_id text, p_payment_id text)
returns text language plpgsql security definer set search_path = public as $$
declare o public.online_orders%rowtype; bk public.bookings%rowtype;
begin
  select * into o from public.online_orders where razorpay_order_id = p_order_id for update;
  if not found then raise exception 'Unknown payment order.'; end if;
  if o.status <> 'created' then return o.status; end if;
  select * into bk from public.bookings where id = o.booking_id for update;
  if bk.status in ('held','expired') then
    begin
      update public.bookings set status = 'confirmed', hold_expires_at = null, paid = paid + o.amount where id = bk.id;
      insert into public.payments (booking_id, amount, method) values (bk.id, o.amount, 'razorpay');
      update public.online_orders set status = 'paid', razorpay_payment_id = p_payment_id, paid_at = now() where id = o.id;
      return 'paid';
    exception when unique_violation then
      null;   -- someone else took the slot after the hold expired: fall through to refund
    end;
  end if;
  update public.online_orders set status = 'refund_needed', razorpay_payment_id = p_payment_id, paid_at = now() where id = o.id;
  insert into public.booking_notes (booking_id, note, created_by_name)
  values (bk.id, 'PAYMENT RECEIVED BUT BOOKING NOT CONFIRMED: refund ' || o.amount || ' to the guest. Razorpay payment ' || p_payment_id, 'System');
  return 'refund_needed';
end $$;

revoke all on public.online_orders, public.enquiries from anon, authenticated;
revoke execute on function public.public_settings() from public, anon, authenticated;
revoke execute on function public.boat_from_prices() from public, anon, authenticated;
revoke execute on function public.boat_month(bigint, date, date) from public, anon, authenticated;
revoke execute on function public.lookup_booking(text, text) from public, anon, authenticated;
revoke execute on function public.submit_enquiry(text, text, text, text, text, date, int, text) from public, anon, authenticated;
revoke execute on function public.set_enquiry_status(bigint, text) from public, anon, authenticated;
revoke execute on function public.create_online_booking(bigint, text, text, boolean, date, text, text, text, int, text, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.release_online_hold(bigint) from public, anon, authenticated;
revoke execute on function public.confirm_online_payment(text, text) from public, anon, authenticated;

grant execute on function public.public_settings() to anon, authenticated;
grant execute on function public.boat_from_prices() to anon, authenticated;
grant execute on function public.boat_month(bigint, date, date) to anon, authenticated;
grant execute on function public.lookup_booking(text, text) to anon, authenticated;
grant execute on function public.submit_enquiry(text, text, text, text, text, date, int, text) to anon, authenticated;
grant execute on function public.set_enquiry_status(bigint, text) to authenticated;
grant select on public.enquiries to authenticated;

-- Only the server function (the secret key) can start or confirm online bookings
grant usage on schema public to service_role;
grant select, insert, update on public.online_orders to service_role;
grant execute on function public.create_online_booking(bigint, text, text, boolean, date, text, text, text, int, text, text, text, text, text) to service_role;
grant execute on function public.release_online_hold(bigint) to service_role;
grant execute on function public.confirm_online_payment(text, text) to service_role;

notify pgrst, 'reload schema';
