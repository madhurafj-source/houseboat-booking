-- Update 9: check-in and check-out for guests, and office notes on bookings.
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to run again.

alter table public.bookings add column if not exists checked_in_at timestamptz;
alter table public.bookings add column if not exists checked_out_at timestamptz;

create table if not exists public.booking_notes (
  id bigserial primary key,
  booking_id bigint not null references public.bookings(id) on delete cascade,
  note text not null check (length(trim(note)) between 1 and 1000),
  created_by uuid references auth.users(id),
  created_by_name text,
  created_at timestamptz not null default now()
);
create index if not exists booking_notes_booking_idx on public.booking_notes (booking_id);
alter table public.booking_notes enable row level security;
drop policy if exists notes_read on public.booking_notes;
create policy notes_read on public.booking_notes for select to authenticated using (public.my_role() in ('admin','staff'));
revoke all on public.booking_notes from anon, authenticated;
grant select on public.booking_notes to authenticated;

drop function if exists public.set_stay(bigint, text);
drop function if exists public.add_booking_note(bigint, text);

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

create or replace function public.cancel_booking(p_booking bigint, p_reason text)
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

revoke execute on function public.set_stay(bigint, text) from public, anon, authenticated;
revoke execute on function public.add_booking_note(bigint, text) from public, anon, authenticated;
grant execute on function public.set_stay(bigint, text) to authenticated;
grant execute on function public.add_booking_note(bigint, text) to authenticated;

notify pgrst, 'reload schema';
