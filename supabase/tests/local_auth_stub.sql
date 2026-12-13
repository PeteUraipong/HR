-- ใช้ทดสอบบน PostgreSQL ธรรมดาเท่านั้น (บน Supabase มี schema auth อยู่แล้ว)
create schema auth;
create table auth.users (id uuid primary key default gen_random_uuid(), email text, raw_user_meta_data jsonb);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
do $$ begin create role anon; exception when duplicate_object then null; end $$;
-- เลียนแบบค่าเริ่มต้นของ Supabase: ตารางใหม่ใน public ให้สิทธิ์ระดับตารางกับ anon/authenticated
-- (การป้องกันจริงอยู่ที่ RLS และการ revoke คอลัมน์เงินใน 0003)
grant usage on schema public, auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
alter default privileges in schema public grant all on tables to anon, authenticated;
alter default privileges in schema public grant all on sequences to anon, authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;
