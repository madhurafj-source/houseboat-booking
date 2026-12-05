-- Make yourself the admin. First create your user in Supabase:
-- Authentication > Users > Add user > Create new user (tick "Auto Confirm User").
-- Then put the same email below and run this.
update public.profiles set role = 'admin', full_name = 'Admin'
where email = 'YOUR-EMAIL@example.com';
