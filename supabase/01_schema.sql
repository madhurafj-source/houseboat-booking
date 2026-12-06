-- =====================================================================
-- Houseboat booking: database schema, security rules and booking logic
-- Run this whole file once in Supabase: SQL Editor > New query > Run.
-- =====================================================================

-- ---------- Settings (one row) ----------
create table public.settings (
  id int primary key default 1 check (id = 1),
  advance_pct numeric not null default 50 check (advance_pct between 1 and 100),
  agent_discount_pct numeric not null default 15 check (agent_discount_pct between 0 and 90),
  weekend_uplift_pct numeric not null default 20 check (weekend_uplift_pct > -100),
  weekend_days int[] not null default '{0,6}',      -- 0 = Sunday ... 6 = Saturday
  hold_minutes int not null default 60 check (hold_minutes between 5 and 10080),
  fill_rooms_first boolean not null default true    -- single rooms go to a boat that already has a room booked that day
);
insert into public.settings default values;

-- ---------- People who can log in ----------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  full_name text,
  role text not null default 'pending' check (role in ('pending','admin','staff','agent')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, email, full_name)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email,'@',1)));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- The role of whoever is logged in (null if not logged in, inactive or pending)
create function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid() and active and role <> 'pending'
$$;

create function public.guard_profile_update() returns trigger
language plpgsql as $$
begin
  if auth.uid() is not null and auth.uid() = old.id and old.role = 'admin'
     and (new.role <> old.role or new.active <> old.active) then
    raise exception 'You cannot remove your own admin access.';
  end if;
  return new;
end $$;
create trigger profile_guard before update on public.profiles
  for each row execute function public.guard_profile_update();

-- ---------- Boats ----------
create table public.boats (
  id bigint generated always as identity primary key,
  name text not null check (length(trim(name)) > 0),
  rooms int not null check (rooms between 1 and 15),
  ac_available boolean not null default false,
  active boolean not null default true,
  photo_url text,
  description text,
  created_at timestamptz not null default now()
);
create unique index boats_name_uq on public.boats (lower(name));

-- ---------- Prices ----------
create table public.price_base (
  boat_id bigint not null references public.boats(id) on delete cascade,
  trip_type text not null check (trip_type in ('full','day')),
  scope text not null check (scope in ('room','boat')),
  ac boolean not null,
  amount numeric not null check (amount >= 0),
  primary key (boat_id, trip_type, scope, ac)
);

create table public.seasons (
  id bigint generated always as identity primary key,
  label text not null,
  from_date date not null,
  to_date date not null,
  uplift_pct numeric not null check (uplift_pct > -100),
  check (to_date >= from_date),
  exclude using gist (daterange(from_date, to_date, '[]') with &&)
);

create table public.date_overrides (
  on_date date primary key,
  label text,
  uplift_pct numeric not null check (uplift_pct > -100)
);

-- ---------- Bookings ----------
create sequence public.booking_ref_seq start 1001;

-- Allowed values for the guest's state (28 states, 8 union territories, or outside India)
create function public.guest_states() returns text[] language sql immutable as $$
  select array[
    'Andhra Pradesh',
    'Arunachal Pradesh',
    'Assam',
    'Bihar',
    'Chhattisgarh',
    'Goa',
    'Gujarat',
    'Haryana',
    'Himachal Pradesh',
    'Jharkhand',
    'Karnataka',
    'Kerala',
    'Madhya Pradesh',
    'Maharashtra',
    'Manipur',
    'Meghalaya',
    'Mizoram',
    'Nagaland',
    'Odisha',
    'Punjab',
    'Rajasthan',
    'Sikkim',
    'Tamil Nadu',
    'Telangana',
    'Tripura',
    'Uttar Pradesh',
    'Uttarakhand',
    'West Bengal',
    'Andaman and Nicobar Islands',
    'Chandigarh',
    'Dadra and Nagar Haveli and Daman and Diu',
    'Delhi',
    'Jammu and Kashmir',
    'Ladakh',
    'Lakshadweep',
    'Puducherry',
    'Outside India'] $$;

create table public.bookings (
  id bigint generated always as identity primary key,
  ref text not null unique,
  boat_id bigint not null references public.boats(id),
  scope text not null check (scope in ('room','boat')),
  room_no int check (room_no >= 1),
  trip_type text not null check (trip_type in ('full','day')),
  ac boolean not null default false,
  check_in date not null,
  guest_name text not null,
  phone text not null,
  email text,
  guest_dob date,
  guest_anniversary date,
  guest_state text check (guest_state is null or guest_state = any (public.guest_states())),
  guests int not null check (guests >= 1),
  food text not null check (food in ('veg','nonveg')),
  decoration text not null default 'none' check (decoration in ('none','birthday','honeymoon','other')),
  notes text,
  total numeric not null check (total >= 0),
  mrp numeric check (mrp is null or mrp >= 0),
  paid numeric not null default 0 check (paid >= 0 and paid <= total),
  status text not null check (status in ('held','confirmed','cancelled','expired')),
  hold_expires_at timestamptz,
  source text not null check (source in ('online','admin','staff','agent')),
  created_by uuid references auth.users(id),
  created_by_name text,
  cancel_requested boolean not null default false,
  checked_in_at timestamptz,
  checked_out_at timestamptz,
  cancel_reason text,
  cancelled_at timestamptz,
  created_at timestamptz not null default now(),
  check ((scope = 'boat' and room_no is null) or (scope = 'room' and room_no is not null))
);
-- Safety net: the same boat/room can never have two live bookings on one date
-- Office notes: a dated log, visible to admin and staff only (never to agents)
create table public.booking_notes (
  id bigserial primary key,
  booking_id bigint not null references public.bookings(id) on delete cascade,
  note text not null check (length(trim(note)) between 1 and 1000),
  created_by uuid references auth.users(id),
  created_by_name text,
  created_at timestamptz not null default now()
);
create index booking_notes_booking_idx on public.booking_notes (booking_id);

create unique index bookings_live_slot on public.bookings (boat_id, check_in, coalesce(room_no, 0))
  where status in ('held','confirmed');
create index bookings_date_idx on public.bookings (check_in);
create index bookings_creator_idx on public.bookings (created_by);

create table public.payments (
  id bigint generated always as identity primary key,
  booking_id bigint not null references public.bookings(id),
  amount numeric not null check (amount > 0),
  method text not null check (method in ('cash','upi','bank_transfer','payment_link','card','other','razorpay')),
  recorded_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

-- Do not let the room count be cut below a room that has an upcoming booking
create function public.guard_boat_update() returns trigger language plpgsql as $$
begin
  if new.rooms < old.rooms and exists (
      select 1 from public.bookings
      where boat_id = old.id and status in ('held','confirmed')
        and check_in >= (now() at time zone 'Asia/Kolkata')::date and room_no > new.rooms) then
    raise exception 'Cannot reduce rooms: an upcoming booking uses a higher room number.';
  end if;
  return new;
end $$;
create trigger boat_guard before update on public.boats
  for each row execute function public.guard_boat_update();

-- =====================================================================
-- Internal helpers (not callable from the website)
-- =====================================================================
create function public.today_ist() returns date language sql stable as $$
  select (now() at time zone 'Asia/Kolkata')::date $$;

create function public.expire_holds() returns void
language sql security definer set search_path = public as $$
  update public.bookings set status = 'expired'
  where status = 'held' and hold_expires_at is not null and hold_expires_at < now();
$$;

-- Price for one option on one date. Most specific rule wins:
-- single date > season > weekend > base price. Returns null when not for sale.
create function public.calc_price(p_boat bigint, p_type text, p_scope text, p_ac boolean, p_date date, p_agent boolean)
returns numeric language plpgsql stable security definer set search_path = public as $$
declare
  b public.boats%rowtype; s public.settings%rowtype;
  base numeric; pct numeric := 0; v numeric; amt numeric;
begin
  select * into b from public.boats where id = p_boat;
  if not found then return null; end if;
  if p_ac and not b.ac_available then return null; end if;
  select amount into base from public.price_base
   where boat_id = p_boat and trip_type = p_type and scope = p_scope and ac = p_ac;
  if base is null or base <= 0 then return null; end if;
  select * into s from public.settings where id = 1;
  if extract(dow from p_date)::int = any (s.weekend_days) then pct := s.weekend_uplift_pct; end if;
  select uplift_pct into v from public.seasons where p_date between from_date and to_date;
  if found then pct := v; end if;
  select uplift_pct into v from public.date_overrides where on_date = p_date;
  if found then pct := v; end if;
  amt := base * (1 + pct / 100.0);
  if p_agent then amt := amt * (1 - s.agent_discount_pct / 100.0); end if;
  return round(amt);
end $$;

-- =====================================================================
-- Functions the website calls
-- =====================================================================

-- Which rooms are free on a date, and is the entire boat free?
create function public.availability(p_boat bigint, p_date date)
returns table (whole_free boolean, free_rooms int[])
language plpgsql security definer set search_path = public as $$
declare n int; whole_taken boolean; taken int[];
begin
  perform public.expire_holds();
  select rooms into n from public.boats where id = p_boat and active;
  if n is null then return; end if;
  select coalesce(bool_or(scope = 'boat'), false),
         coalesce(array_agg(room_no) filter (where scope = 'room'), '{}')
    into whole_taken, taken
    from public.bookings
   where boat_id = p_boat and check_in = p_date and status in ('held','confirmed');
  whole_free := (not whole_taken) and cardinality(taken) = 0;
  free_rooms := case when whole_taken then '{}'::int[]
                else array(select g from generate_series(1, n) g where not (g = any (taken))) end;
  return next;
end $$;

-- Price shown to the person asking: agents get the agent rate
create function public.quote(p_boat bigint, p_scope text, p_type text, p_ac boolean, p_date date)
returns numeric language plpgsql stable security definer set search_path = public as $$
declare sc text := p_scope; n int;
begin
  select rooms into n from public.boats where id = p_boat;
  if n = 1 then sc := 'boat'; end if;
  return public.calc_price(p_boat, p_type, sc, p_ac, p_date, public.my_role() = 'agent');
end $$;

-- The customer price (MRP): what a walk-in customer pays, with no agent discount
create function public.quote_mrp(p_boat bigint, p_scope text, p_type text, p_ac boolean, p_date date)
returns numeric language plpgsql stable security definer set search_path = public as $$
declare sc text := p_scope; n int;
begin
  if public.my_role() is null then raise exception 'Please log in.'; end if;
  select rooms into n from public.boats where id = p_boat;
  if n = 1 then sc := 'boat'; end if;
  return public.calc_price(p_boat, p_type, sc, p_ac, p_date, false);
end $$;

-- Which rooms are taken, for calendars. Admin, staff and agents.
-- No guest details. The booking reference and price are included only for
-- admin and staff, and for an agent's own bookings.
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

-- Prices for every active boat and option over a date range (the calendar hover).
-- Agents get agent rates. Options with no price are left out.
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

-- Create a booking (admin, staff or agent). Every rule is checked here.
create function public.create_booking(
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

-- Record a payment received later (for example the balance at boarding)
create function public.record_payment(p_booking bigint, p_amount numeric, p_method text)
returns public.bookings language plpgsql security definer set search_path = public as $$
declare bk public.bookings%rowtype;
begin
  if public.my_role() not in ('admin','staff') then raise exception 'You do not have permission to record payments.'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Enter an amount above zero.'; end if;
  if coalesce(p_method,'') not in ('cash','upi','bank_transfer','payment_link','card','other') then
    raise exception 'Choose how the payment was received.'; end if;
  perform public.expire_holds();
  select * into bk from public.bookings where id = p_booking for update;
  if not found then raise exception 'Booking not found.'; end if;
  if bk.status not in ('held','confirmed') then
    raise exception 'This booking is % and cannot take a payment.', bk.status; end if;
  if bk.paid + p_amount > bk.total then raise exception 'That is more than the balance due (%).', bk.total - bk.paid; end if;
  update public.bookings
     set paid = paid + p_amount, status = 'confirmed', hold_expires_at = null
   where id = bk.id returning * into bk;
  insert into public.payments (booking_id, amount, method, recorded_by) values (bk.id, p_amount, p_method, auth.uid());
  return bk;
end $$;

create function public.cancel_booking(p_booking bigint, p_reason text)
returns public.bookings language plpgsql security definer set search_path = public as $$
declare bk public.bookings%rowtype;
begin
  if public.my_role() not in ('admin','staff') then raise exception 'You do not have permission to cancel bookings.'; end if;
  if exists (select 1 from public.bookings where id = p_booking and checked_in_at is not null) then
    raise exception 'This guest has already checked in, so the booking cannot be cancelled.';
  end if;
  update public.bookings
     set status = 'cancelled', cancelled_at = now(), cancel_reason = nullif(trim(coalesce(p_reason,'')),''), hold_expires_at = null
   where id = p_booking and status in ('held','confirmed')
   returning * into bk;
  if not found then raise exception 'Booking not found or already closed.'; end if;
  return bk;
end $$;

-- Check a guest in or out, or undo it by mistake (admin and staff)
create function public.set_stay(p_booking bigint, p_action text)
returns public.bookings language plpgsql security definer set search_path = public as $$
declare bk public.bookings%rowtype;
begin
  if public.my_role() not in ('admin','staff') then raise exception 'You do not have permission to do this.'; end if;
  select * into bk from public.bookings where id = p_booking for update;
  if not found then raise exception 'Booking not found.'; end if;
  if bk.status <> 'confirmed' then raise exception 'Only a confirmed booking can be checked in or out.'; end if;
  if p_action = 'checkin' then
    if bk.checked_in_at is not null then raise exception 'Already checked in.'; end if;
    if bk.check_in > public.today_ist() and public.my_role() <> 'admin' then raise exception 'Check-in opens on the booking date.'; end if;
    update public.bookings set checked_in_at = now() where id = p_booking returning * into bk;
  elsif p_action = 'checkout' then
    if bk.checked_in_at is null then raise exception 'Check the guest in first.'; end if;
    if bk.checked_out_at is not null then raise exception 'Already checked out.'; end if;
    update public.bookings set checked_out_at = now() where id = p_booking returning * into bk;
  elsif p_action = 'undo_checkin' then
    if bk.checked_in_at is null then raise exception 'Not checked in.'; end if;
    if bk.checked_out_at is not null then raise exception 'Undo the check-out first.'; end if;
    update public.bookings set checked_in_at = null where id = p_booking returning * into bk;
  elsif p_action = 'undo_checkout' then
    if bk.checked_out_at is null then raise exception 'Not checked out.'; end if;
    update public.bookings set checked_out_at = null where id = p_booking returning * into bk;
  else
    raise exception 'Unknown action.';
  end if;
  return bk;
end $$;

-- Add an office note to a booking (admin and staff)
create function public.add_booking_note(p_booking bigint, p_note text)
returns public.booking_notes language plpgsql security definer set search_path = public as $$
declare n public.booking_notes%rowtype;
begin
  if public.my_role() not in ('admin','staff') then raise exception 'You do not have permission to add notes.'; end if;
  if p_note is null or length(trim(p_note)) = 0 then raise exception 'Write a note first.'; end if;
  if length(trim(p_note)) > 1000 then raise exception 'The note is too long (1000 characters at most).'; end if;
  if not exists (select 1 from public.bookings where id = p_booking) then raise exception 'Booking not found.'; end if;
  insert into public.booking_notes (booking_id, note, created_by, created_by_name)
  values (p_booking, trim(p_note), auth.uid(), (select coalesce(full_name, email) from public.profiles where id = auth.uid()))
  returning * into n;
  return n;
end $$;

-- Agents cannot cancel; they can ask the office to
create function public.request_cancel(p_booking bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.my_role() <> 'agent' then raise exception 'Only agents use this.'; end if;
  update public.bookings set cancel_requested = true
   where id = p_booking and created_by = auth.uid() and status in ('held','confirmed');
  if not found then raise exception 'Booking not found.'; end if;
end $$;

create function public.update_guest_details(p_booking bigint, p_name text, p_phone text, p_email text,
  p_guests int, p_food text, p_decor text, p_notes text, p_dob date, p_anniversary date, p_state text)
returns public.bookings language plpgsql security definer set search_path = public as $$
declare bk public.bookings%rowtype;
begin
  if public.my_role() not in ('admin','staff') then raise exception 'You do not have permission to edit bookings.'; end if;
  if p_name is null or length(trim(p_name)) = 0 then raise exception 'Guest name is required.'; end if;
  if p_phone is null or p_phone !~ '^[0-9+ -]{8,15}$' then raise exception 'Enter a valid phone number.'; end if;
  if p_guests is null or p_guests < 1 then raise exception 'Number of guests must be at least 1.'; end if;
  if p_food not in ('veg','nonveg') then raise exception 'Choose veg or non-veg.'; end if;
  if p_decor not in ('none','birthday','honeymoon','other') then raise exception 'Invalid decoration choice.'; end if;
  if p_dob is not null and (p_dob > public.today_ist() or p_dob < date '1900-01-01') then raise exception 'Check the date of birth.'; end if;
  if p_anniversary is not null and (p_anniversary > public.today_ist() or p_anniversary < date '1900-01-01') then raise exception 'Check the anniversary date.'; end if;
  if nullif(trim(coalesce(p_state,'')),'') is not null and not (trim(p_state) = any (public.guest_states())) then raise exception 'Choose a valid state.'; end if;
  update public.bookings set guest_name = trim(p_name), phone = trim(p_phone),
      email = nullif(trim(coalesce(p_email,'')),''), guests = p_guests, food = p_food,
      decoration = p_decor, notes = nullif(trim(coalesce(p_notes,'')),''),
      guest_dob = p_dob, guest_anniversary = p_anniversary, guest_state = nullif(trim(coalesce(p_state,'')),'')
   where id = p_booking returning * into bk;
  if not found then raise exception 'Booking not found.'; end if;
  return bk;
end $$;

-- =====================================================================
-- Who can read and change what (Row Level Security)
-- =====================================================================
alter table public.settings enable row level security;
alter table public.profiles enable row level security;
alter table public.boats enable row level security;
alter table public.price_base enable row level security;
alter table public.seasons enable row level security;
alter table public.date_overrides enable row level security;
alter table public.bookings enable row level security;
alter table public.payments enable row level security;
alter table public.booking_notes enable row level security;

create policy settings_read on public.settings for select to authenticated using (public.my_role() is not null);
create policy settings_write on public.settings for update to authenticated using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

create policy profiles_self on public.profiles for select to authenticated using (id = auth.uid());
create policy profiles_admin_read on public.profiles for select to authenticated using (public.my_role() = 'admin');
create policy profiles_admin_write on public.profiles for update to authenticated using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

create policy boats_read on public.boats for select to anon, authenticated using (true);
create policy boats_admin_ins on public.boats for insert to authenticated with check (public.my_role() = 'admin');
create policy boats_admin_upd on public.boats for update to authenticated using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

create policy price_read on public.price_base for select to authenticated using (public.my_role() in ('admin','staff'));
create policy price_write on public.price_base for all to authenticated using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
create policy seasons_read on public.seasons for select to authenticated using (public.my_role() in ('admin','staff'));
create policy seasons_write on public.seasons for all to authenticated using (public.my_role() = 'admin') with check (public.my_role() = 'admin');
create policy dates_read on public.date_overrides for select to authenticated using (public.my_role() in ('admin','staff'));
create policy dates_write on public.date_overrides for all to authenticated using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

create policy bookings_staff_read on public.bookings for select to authenticated using (public.my_role() in ('admin','staff'));
create policy bookings_agent_read on public.bookings for select to authenticated using (public.my_role() = 'agent' and created_by = auth.uid());
create policy notes_read on public.booking_notes for select to authenticated using (public.my_role() in ('admin','staff'));
create policy payments_read on public.payments for select to authenticated using (public.my_role() in ('admin','staff'));

-- Bookings and payments can only be changed through the functions above
revoke insert, update, delete, truncate on public.bookings, public.payments, public.booking_notes from anon, authenticated;
revoke all on public.bookings, public.payments, public.booking_notes from anon;
revoke all on public.settings, public.profiles, public.price_base, public.seasons, public.date_overrides, public.boats from anon;
grant select on public.boats to anon;
revoke delete, truncate on public.boats, public.profiles, public.settings from authenticated;
revoke insert on public.profiles, public.settings from authenticated;

-- =====================================================================
-- Guest website: online orders, enquiries and the public functions
-- =====================================================================

-- Online payments: one row per Razorpay order
create table public.online_orders (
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
create table public.enquiries (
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
create index enquiries_phone_idx on public.enquiries (phone, created_at);
alter table public.enquiries enable row level security;
create policy enquiries_read on public.enquiries for select to authenticated using (public.my_role() in ('admin','staff'));

-- What the website needs to know about the rules
create function public.public_settings()
returns table (advance_pct numeric, hold_minutes int)
language sql stable security definer set search_path = public as $$
  select advance_pct, least(hold_minutes, 30) from public.settings where id = 1;
$$;

-- "From" prices for the boat list (base prices, before weekend and season changes)
create function public.boat_from_prices()
returns table (boat_id bigint, from_boat numeric, from_room numeric)
language sql stable security definer set search_path = public as $$
  select b.id,
         min(p.amount) filter (where p.scope = 'boat' and p.amount > 0),
         min(p.amount) filter (where p.scope = 'room' and p.amount > 0 and b.rooms > 1)
    from public.boats b left join public.price_base p on p.boat_id = b.id
   where b.active group by b.id;
$$;

-- Single rooms: should this date's room go to another boat first? Returns that boat's name, or null.
-- Applies when this boat has nothing booked that day, and another boat already has some (but not all) rooms booked.
create function public.fill_other_boat(p_boat bigint, p_date date)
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

-- One boat, one date range: who is free and what every option costs (customer prices).
-- Price keys look like full_boat_non, full_room_ac, day_boat_non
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

-- A guest looks up their own booking with the reference and phone number
create function public.lookup_booking(p_ref text, p_phone text)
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
create function public.submit_enquiry(p_kind text, p_subject text, p_name text, p_phone text, p_email text,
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

create function public.set_enquiry_status(p_id bigint, p_status text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if public.my_role() not in ('admin','staff') then raise exception 'You do not have permission to do this.'; end if;
  if p_status not in ('new','contacted','closed') then raise exception 'Unknown status.'; end if;
  update public.enquiries set status = p_status, handled_by = (select coalesce(full_name, email) from public.profiles where id = auth.uid()), handled_at = now()
   where id = p_id;
  if not found then raise exception 'Enquiry not found.'; end if;
end $$;

-- Hold a boat or room for a guest who is about to pay online. Only the server function can call this.
create function public.create_online_booking(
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

-- Give up a hold when the payment could not be started
create function public.release_online_hold(p_booking bigint)
returns void language sql security definer set search_path = public as $$
  update public.bookings set status = 'cancelled', cancelled_at = now(), cancel_reason = 'Payment not started', hold_expires_at = null
   where id = p_booking and source = 'online' and status = 'held' and paid = 0;
$$;

-- Razorpay says the money arrived: confirm the booking. Safe to call twice.
-- Returns 'paid', or 'refund_needed' if the boat was lost in the meantime.
create function public.confirm_online_payment(p_order_id text, p_payment_id text)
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

-- Function permissions
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.my_role() to authenticated;
grant execute on function public.availability(bigint, date) to anon, authenticated;
grant execute on function public.quote(bigint, text, text, boolean, date) to anon, authenticated;
grant execute on function public.quote_mrp(bigint, text, text, boolean, date) to authenticated;
grant execute on function public.occupancy(date, date) to authenticated;
grant execute on function public.calendar_prices(date, date) to authenticated;
grant execute on function public.create_booking(bigint, text, int, text, boolean, date, text, text, text, int, text, text, text, text, text, date, date, text) to authenticated;
grant execute on function public.record_payment(bigint, numeric, text) to authenticated;
grant execute on function public.cancel_booking(bigint, text) to authenticated;
grant execute on function public.request_cancel(bigint) to authenticated;
grant execute on function public.set_stay(bigint, text) to authenticated;
grant execute on function public.add_booking_note(bigint, text) to authenticated;
grant execute on function public.public_settings() to anon, authenticated;
grant execute on function public.boat_from_prices() to anon, authenticated;
grant execute on function public.boat_month(bigint, date, date) to anon, authenticated;
grant execute on function public.fill_other_boat(bigint, date) to authenticated;
grant execute on function public.lookup_booking(text, text) to anon, authenticated;
grant execute on function public.submit_enquiry(text, text, text, text, text, date, int, text) to anon, authenticated;
grant execute on function public.set_enquiry_status(bigint, text) to authenticated;
-- Only the server function (the secret key) can start or confirm online bookings
grant execute on function public.create_online_booking(bigint, text, text, boolean, date, text, text, text, int, text, text, text, text, text) to service_role;
grant execute on function public.release_online_hold(bigint) to service_role;
grant execute on function public.confirm_online_payment(text, text) to service_role;
grant execute on function public.update_guest_details(bigint, text, text, text, int, text, text, text, date, date, text) to authenticated;

-- Explicit permissions. Newer Supabase projects do not give the website access to
-- your tables automatically, so we grant exactly what is needed. Safe to run again.
-- (Row Level Security in 01_schema.sql still decides who sees which rows.)
grant usage on schema public to anon, authenticated;
grant select on public.boats to anon;
grant select, insert, update on public.boats to authenticated;
grant select, update on public.profiles to authenticated;
grant select, update on public.settings to authenticated;
grant select, insert, update, delete on public.price_base, public.seasons, public.date_overrides to authenticated;
grant select on public.bookings, public.payments, public.booking_notes, public.enquiries to authenticated;
grant usage on schema public to service_role;
grant select, insert, update on public.profiles to service_role;
grant select, insert, update on public.online_orders to service_role;
