-- Run after 01_schema.sql. Creates a public folder for boat photos that only admins can change.
insert into storage.buckets (id, name, public) values ('boat-photos', 'boat-photos', true)
on conflict (id) do nothing;

create policy "Anyone can view boat photos" on storage.objects for select
  using (bucket_id = 'boat-photos');
create policy "Admins can add boat photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'boat-photos' and public.my_role() = 'admin');
create policy "Admins can replace boat photos" on storage.objects for update to authenticated
  using (bucket_id = 'boat-photos' and public.my_role() = 'admin');
create policy "Admins can delete boat photos" on storage.objects for delete to authenticated
  using (bucket_id = 'boat-photos' and public.my_role() = 'admin');
