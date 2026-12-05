-- Update 5: collect the guest's state, date of birth and anniversary.
-- Run once in Supabase: SQL Editor > New query > paste > Run.
-- Your existing bookings are kept. Safe to run again.

alter table public.bookings
  add column if not exists guest_dob date,
  add column if not exists guest_anniversary date,
  add column if not exists guest_state text;

-- Allowed values for the guest's state (28 states, 8 union territories, or outside India)
create or replace function public.guest_states() returns text[] language sql immutable as $$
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

alter table public.bookings drop constraint if exists bookings_guest_state_check;
alter table public.bookings add constraint bookings_guest_state_check
  check (guest_state is null or guest_state = any (public.guest_states()));

-- Replace the two booking functions (the old versions have a different argument list)
drop function if exists public.create_booking(bigint, text, int, text, boolean, date, text, text, text, int, text, text, text, text, text);
drop function if exists public.create_booking(bigint, text, int, text, boolean, date, text, text, text, int, text, text, text, text, text, date, date, text);
drop function if exists public.update_guest_details(bigint, text, text, text, int, text, text, text);
drop function if exists public.update_guest_details(bigint, text, text, text, int, text, text, text, date, date, text);

create function public.create_booking(
  p_boat bigint, p_scope text, p_room int, p_type text, p_ac boolean, p_date date,
  p_name text, p_phone text, p_email text, p_guests int, p_food text, p_decor text,
  p_notes text, p_payment text, p_method text,
  p_dob date default null, p_anniversary date default null, p_state text default null)
returns public.bookings language plpgsql security definer set search_path = public as $$
declare
  r text := public.my_role();
  b public.boats%rowtype; s public.settings%rowtype; bk public.bookings%rowtype;
  sc text := p_scope; rm int := p_room; total numeric; paid numeric := 0;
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

  select * into s from public.settings where id = 1;
  if p_payment = 'full' then paid := total;
  elsif p_payment = 'advance' then paid := round(total * s.advance_pct / 100.0);
  end if;
  if paid > 0 then st := 'confirmed'; else st := 'held'; hold := now() + make_interval(mins => s.hold_minutes); end if;

  insert into public.bookings (ref, boat_id, scope, room_no, trip_type, ac, check_in, guest_name, phone, email,
      guest_dob, guest_anniversary, guest_state, guests, food, decoration, notes, total, paid, status, hold_expires_at, source, created_by, created_by_name)
  values ('HB' || nextval('public.booking_ref_seq'), b.id, sc, rm, p_type, coalesce(p_ac,false), p_date,
      trim(p_name), trim(p_phone), nullif(trim(coalesce(p_email,'')),''),
      p_dob, p_anniversary, nullif(trim(coalesce(p_state,'')),''), p_guests, p_food, coalesce(p_decor,'none'),
      nullif(trim(coalesce(p_notes,'')),''), total, paid, st, hold, r, auth.uid(),
      (select coalesce(full_name, email) from public.profiles where id = auth.uid()))
  returning * into bk;

  if paid > 0 then
    insert into public.payments (booking_id, amount, method, recorded_by) values (bk.id, paid, p_method, auth.uid());
  end if;
  return bk;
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

revoke execute on function public.guest_states() from public, anon, authenticated;
revoke execute on function public.create_booking(bigint, text, int, text, boolean, date, text, text, text, int, text, text, text, text, text, date, date, text) from public, anon, authenticated;
revoke execute on function public.update_guest_details(bigint, text, text, text, int, text, text, text, date, date, text) from public, anon, authenticated;
grant execute on function public.create_booking(bigint, text, int, text, boolean, date, text, text, text, int, text, text, text, text, text, date, date, text) to authenticated;
grant execute on function public.update_guest_details(bigint, text, text, text, int, text, text, text, date, date, text) to authenticated;

notify pgrst, 'reload schema';
