-- Update 7: lets the "manage-users" function (secret key) read and write profiles.
-- Run once in Supabase: SQL Editor > New query > paste > Run. Safe to run again.
grant usage on schema public to service_role;
grant select, insert, update on public.profiles to service_role;
