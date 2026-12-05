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
