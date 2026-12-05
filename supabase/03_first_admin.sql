-- Make yourself the admin.
-- 1) Create your user in Supabase: Authentication > Users > Add user > Create new user
--    (tick "Auto Confirm User").
-- 2) Put the same email below (keep the quotes) and run this.
-- It works even if the user was created before the database was set up.
insert into public.profiles (id, email, full_name, role)
select id, email, 'Admin', 'admin' from auth.users
where email = 'YOUR-EMAIL@example.com'
on conflict (id) do update set role = 'admin', active = true;

-- Check: this should show one row with role = admin
select email, role, active from public.profiles where role = 'admin';
