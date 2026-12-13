-- =====================================================================
-- 0003: ระบบลางาน (ย้ายจากต้นแบบ Google Sheets + Apps Script)
-- รันต่อจาก 0002
--
-- สิ่งที่เพิ่ม
--   - บัญชีผู้ใช้แบบ username (profiles) สมัครเองแล้วรอเปิดสิทธิ์ บัญชีแรก = founder
--   - พนักงานอยู่ได้หลายทีม, วันหยุดประจำสัปดาห์, โควต้าลาแบบตามกฎหมายหรือกำหนดเอง
--   - สิทธิ์รายคนแบบเลือกทีมได้ (employee_permissions) ใช้คู่กับบทบาทเดิม
--   - ยื่น/อนุมัติ/ยกเลิกใบลาผ่านฟังก์ชันฝั่งเซิร์ฟเวอร์ (กฎทั้งหมดอยู่ที่นี่)
--   - เงินเดือน รายได้อื่น สวัสดิการ เห็นได้เฉพาะ founder (ตัดสิทธิ์ระดับคอลัมน์)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. ปรับตารางพนักงาน
-- ---------------------------------------------------------------------
drop view if exists announcement_ack_status;
drop view if exists employee_directory;

alter table employees drop column display_name;
alter table employees alter column first_name drop not null;
alter table employees alter column last_name drop not null;
alter table employees add column display_name text
  generated always as (nickname || coalesce(' (' || nullif(first_name, '') || ')', '')) stored;

-- ต้นแบบยังไม่มีเงินเดือนของทุกคน จึงเลิกบังคับ
do $$
declare c text;
begin
  for c in select conname from pg_constraint
           where conrelid = 'employees'::regclass and contype = 'c'
             and pg_get_constraintdef(oid) like '%pay_type%'
  loop
    execute format('alter table employees drop constraint %I', c);
  end loop;
end $$;

alter table employees
  add column position_title     text,
  add column days_off           smallint[] not null default '{}',  -- 0 = อาทิตย์ ... 6 = เสาร์
  add column personal_quota     numeric(5,1),   -- null = ตามกฎหมาย
  add column vacation_quota     numeric(5,1),   -- null = ตามกฎหมาย (6 วันเมื่อครบ 1 ปี)
  add column sick_quota         numeric(5,1),   -- null = ตามกฎหมาย (30 วัน)
  add column other_income       numeric(12,2),
  add column other_income_note  text,
  add column benefits           text,
  add column notes              text,
  add column photo_path         text,
  add column updated_at         timestamptz not null default now();

-- ทีมเพิ่มเติม (ทีมหลักอยู่ที่ employees.team_id)
create table employee_teams (
  employee_id uuid not null references employees(id) on delete cascade,
  team_id     uuid not null references teams(id) on delete cascade,
  primary key (employee_id, team_id)
);

create or replace function employee_team_ids(emp uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(t), '{}') from (
    select team_id as t from employees where id = emp and team_id is not null
    union
    select team_id from employee_teams where employee_id = emp
  ) x
$$;

-- เปิดใหม่: รายชื่อที่ทุกคนในธุรกิจเห็น (ไม่มีข้อมูลเงิน)
create view employee_directory as
select id, company_id, display_name, nickname, first_name, team_id, position_title, status, days_off
from employees
where company_id = current_company_id();

-- ---------------------------------------------------------------------
-- 2. บัญชีผู้ใช้ (ล็อกอินด้วยชื่อผู้ใช้)
-- ---------------------------------------------------------------------
create type account_status as enum ('pending', 'active', 'disabled');

create table profiles (
  id            uuid primary key,          -- = auth.users.id
  company_id    uuid not null references companies(id) on delete cascade,
  username      text not null,
  display_name  text not null,
  status        account_status not null default 'pending',
  created_at    timestamptz not null default now(),
  last_login_at timestamptz
);
create unique index profiles_username_uniq on profiles (lower(username));

-- ผู้ใช้ที่ใช้งานได้ต้องมีบัญชี active และผูกกับพนักงาน active
create or replace function current_employee_id() returns uuid
language sql stable security definer set search_path = public as $$
  select e.id from employees e
  join profiles p on p.id = e.user_id and p.status = 'active'
  where e.user_id = auth.uid() and e.status = 'active'
  limit 1
$$;

create or replace function current_company_id() returns uuid
language sql stable security definer set search_path = public as $$
  select company_id from profiles where id = auth.uid()
$$;

-- สร้างโปรไฟล์อัตโนมัติเมื่อสมัคร บัญชีแรกของธุรกิจเป็น founder ทันที
create or replace function handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  c uuid := nullif(meta->>'company_id', '')::uuid;
  first_user boolean;
  emp uuid := nullif(meta->>'employee_id', '')::uuid;
  owner_role uuid;
begin
  if c is null then select id into c from companies order by created_at limit 1; end if;
  if c is null then raise exception 'ยังไม่มีข้อมูลธุรกิจในระบบ'; end if;
  if coalesce(trim(meta->>'username'), '') = '' then raise exception 'ต้องมีชื่อผู้ใช้'; end if;
  if length(trim(meta->>'username')) < 3 then raise exception 'ชื่อผู้ใช้ต้องมีอย่างน้อย 3 ตัวอักษร'; end if;
  if exists (select 1 from profiles where lower(username) = lower(trim(meta->>'username'))) then
    raise exception 'ชื่อผู้ใช้นี้มีคนใช้แล้ว';
  end if;

  select not exists (select 1 from profiles where company_id = c) into first_user;

  insert into profiles (id, company_id, username, display_name, status)
  values (new.id, c, trim(meta->>'username'),
          coalesce(nullif(trim(meta->>'display_name'), ''), trim(meta->>'username')),
          case when first_user then 'active'::account_status else 'pending'::account_status end);

  if first_user then
    if emp is null or not exists (select 1 from employees where id = emp and company_id = c and user_id is null) then
      insert into employees (company_id, nickname, employee_code)
      values (c, coalesce(nullif(trim(meta->>'display_name'), ''), trim(meta->>'username')), null)
      returning id into emp;
    end if;
    update employees set user_id = new.id where id = emp;
    select id into owner_role from roles where company_id = c and is_owner limit 1;
    if owner_role is null then
      insert into roles (company_id, name, is_owner) values (c, 'เจ้าของ', true) returning id into owner_role;
    end if;
    insert into employee_roles values (emp, owner_role) on conflict do nothing;
  end if;
  return new;
end $$;

-- ใน Supabase ตาราง auth.users มีอยู่แล้ว
create trigger on_auth_user_created after insert on auth.users
  for each row execute function handle_new_user();

-- ก่อนล็อกอิน: แปลงชื่อผู้ใช้เป็นอีเมลภายในที่ระบบสร้างไว้
create or replace function login_email(p_username text) returns text
language sql stable security definer set search_path = public, auth as $$
  select u.email::text from auth.users u join profiles p on p.id = u.id
  where lower(p.username) = lower(trim(p_username))
$$;

-- หน้าแรกก่อนล็อกอิน: มีผู้ใช้แล้วหรือยัง ถ้ายังไม่มี ให้เลือกว่าตัวเองคือพนักงานคนไหน
create or replace function setup_status() returns jsonb
language sql stable security definer set search_path = public as $$
  select case when exists (select 1 from profiles)
    then jsonb_build_object('has_users', true)
    else jsonb_build_object('has_users', false,
           'employees', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nickname', nickname) order by employee_code)
                                  from employees where user_id is null and status = 'active'), '[]'::jsonb))
  end
$$;

-- บันทึกเวลาเข้าใช้ล่าสุด
create or replace function touch_login() returns void
language sql security definer set search_path = public as $$
  update profiles set last_login_at = now() where id = auth.uid()
$$;

alter table profiles enable row level security;
create policy profiles_self on profiles for select using (id = auth.uid());
create policy profiles_admin on profiles for select
  using (company_id = current_company_id() and has_company_permission('roles.manage'));

-- ---------------------------------------------------------------------
-- 3. สิทธิ์รายคน (ใช้คู่กับบทบาท) — ขอบเขต self / team (ทีมที่เป็นหัวหน้า) / teams (เลือกทีม) / all
-- ---------------------------------------------------------------------
create table employee_permissions (
  employee_id uuid not null references employees(id) on delete cascade,
  permission  text not null,
  scope       text not null check (scope in ('self', 'team', 'teams', 'all')),
  team_ids    uuid[] not null default '{}',
  primary key (employee_id, permission)
);

create or replace function has_permission(perm text, subject uuid) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare
  me uuid := current_employee_id();
  co uuid := current_company_id();
  s_company uuid;
  s_teams uuid[];
  led uuid[];
begin
  if me is null then return false; end if;
  select company_id into s_company from employees where id = subject;
  if s_company is null or s_company <> co then return false; end if;
  if is_owner() then return true; end if;
  s_teams := employee_team_ids(subject);
  select coalesce(array_agg(id), '{}') into led from teams where lead_employee_id = me;
  return exists (
    select 1 from (
      select rp.scope::text as scope, '{}'::uuid[] as team_ids
      from employee_roles er join role_permissions rp on rp.role_id = er.role_id
      where er.employee_id = me and rp.permission = perm
      union all
      select ep.scope, ep.team_ids from employee_permissions ep
      where ep.employee_id = me and ep.permission = perm
    ) g
    where g.scope = 'all'
       or (g.scope = 'self'  and subject = me)
       or (g.scope = 'team'  and (subject = me or s_teams && led))
       or (g.scope = 'teams' and (subject = me or s_teams && g.team_ids
                                  or '{00000000-0000-0000-0000-000000000000}'::uuid[] && g.team_ids))
  );
end $$;
-- หมายเหตุ: team_ids ที่มีค่า 0000…0000 หมายถึง "ทุกทีม"

create or replace function has_company_permission(perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select current_employee_id() is not null and (is_owner() or exists (
    select 1 from employee_roles er join role_permissions rp on rp.role_id = er.role_id
    where er.employee_id = current_employee_id() and rp.permission = perm and rp.scope = 'all'
  ) or exists (
    select 1 from employee_permissions ep
    where ep.employee_id = current_employee_id() and ep.permission = perm
      and (ep.scope = 'all' or '{00000000-0000-0000-0000-000000000000}'::uuid[] && ep.team_ids)
  ))
$$;

-- ยกเลิกสิทธิ์ owner ถ้าบัญชีถูกปิด
create or replace function is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from employee_roles er join roles r on r.id = er.role_id
    where er.employee_id = current_employee_id() and r.is_owner
  )
$$;

alter table employee_permissions enable row level security;
create policy employee_permissions_read on employee_permissions for select
  using (employee_id = current_employee_id() or has_company_permission('roles.manage'));

alter table employee_teams enable row level security;
create policy employee_teams_read on employee_teams for select
  using (exists (select 1 from employees e where e.id = employee_id and e.company_id = current_company_id()));

-- สิทธิ์ทั้งหมดของฉัน (ให้แอปใช้ซ่อนเมนู) — ฝั่งเซิร์ฟเวอร์ยังตรวจซ้ำทุกครั้ง
create or replace function my_access() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'profile', (select jsonb_build_object('id', id, 'username', username, 'display_name', display_name, 'status', status)
                from profiles where id = auth.uid()),
    'employee_id', current_employee_id(),
    'company_id', current_company_id(),
    'is_owner', is_owner(),
    'perms', coalesce((
      select jsonb_object_agg(permission, scope) from (
        select distinct on (permission) permission, scope from (
          select rp.permission, rp.scope::text as scope,
                 case rp.scope::text when 'all' then 4 when 'teams' then 3 when 'team' then 2 else 1 end as rank
          from employee_roles er join role_permissions rp on rp.role_id = er.role_id
          where er.employee_id = current_employee_id()
          union all
          select permission, scope,
                 case scope when 'all' then 4 when 'teams' then 3 when 'team' then 2 else 1 end
          from employee_permissions where employee_id = current_employee_id()
        ) x order by permission, rank desc
      ) y), '{}'::jsonb)
  )
$$;

-- ---------------------------------------------------------------------
-- 4. ตัดสิทธิ์คอลัมน์เงิน: เห็นได้ผ่านฟังก์ชัน payroll_rows (เฉพาะ founder)
-- ---------------------------------------------------------------------
revoke select, insert, update on employees from authenticated;
grant select (id, company_id, user_id, employee_code, nickname, first_name, last_name, display_name,
              team_id, position_id, position_title, start_date, end_date, status, days_off,
              personal_quota, vacation_quota, sick_quota, notes, photo_path, phone,
              emergency_contact, created_at, updated_at)
  on employees to authenticated;
-- การเขียนข้อมูลพนักงานทำผ่าน save_employee เท่านั้น
drop policy if exists employees_manage on employees;

-- ---------------------------------------------------------------------
-- 5. ประเภทลาและใบลา
-- ---------------------------------------------------------------------
alter table leave_types
  add column code  text,
  add column color text;
create unique index leave_types_code_uniq on leave_types (company_id, code);

alter table leave_requests
  add column request_no   text,
  add column requested_by uuid references employees(id);

-- ค่ากฎหมายตั้งต้น (แก้ได้ใน company_settings)
create or replace function setting_num(p_company uuid, p_key text, p_default numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((
    select (value #>> '{}')::numeric from company_settings
    where company_id = p_company and key = p_key and effective_from <= current_date
    order by effective_from desc limit 1), p_default)
$$;

-- วันทำงานในช่วงที่ลา (ไม่นับวันหยุดประจำสัปดาห์ของคนนั้น)
create or replace function leave_work_dates(p_emp uuid, p_start date, p_end date) returns setof date
language sql stable security definer set search_path = public as $$
  select d::date from generate_series(p_start, p_end, interval '1 day') d
  where not (extract(dow from d)::smallint = any (coalesce((select days_off from employees where id = p_emp), '{}'::smallint[])))
$$;

create or replace function leave_days_in_year(p_emp uuid, p_start date, p_end date, p_half boolean, p_year int)
returns numeric language sql stable security definer set search_path = public as $$
  select count(*)::numeric * case when p_half then 0.5 else 1 end
  from leave_work_dates(p_emp, p_start, p_end) d where extract(year from d) = p_year
$$;

-- โควต้าต่อปี: กำหนดเอง หรือ ตามกฎหมาย (พักร้อนได้เมื่อครบ 1 ปีภายในปีนั้น)
create or replace function leave_quota(p_emp uuid, p_code text, p_year int) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare e employees;
begin
  select * into e from employees where id = p_emp;
  if p_code = 'personal' then
    return coalesce(e.personal_quota, setting_num(e.company_id, 'leave.law.personal', 3));
  elsif p_code = 'sick' then
    return coalesce(e.sick_quota, setting_num(e.company_id, 'leave.law.sick', 30));
  elsif p_code = 'vacation' then
    if e.vacation_quota is not null then return e.vacation_quota; end if;
    if e.start_date is null then return 0; end if;
    if (e.start_date + interval '1 year')::date <= make_date(p_year, 12, 31) then
      return setting_num(e.company_id, 'leave.law.vacation', 6);
    end if;
    return 0;
  end if;
  return 0;
end $$;

create or replace function leave_used(p_emp uuid, p_type uuid, p_year int, p_statuses approval_status[])
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(sum(leave_days_in_year(r.employee_id, r.start_date, r.end_date, r.half_day, p_year)), 0)
  from leave_requests r
  where r.employee_id = p_emp and r.leave_type_id = p_type and r.status = any (p_statuses)
    and r.start_date <= make_date(p_year, 12, 31) and r.end_date >= make_date(p_year, 1, 1)
$$;

-- สรุปวันลารายคนรายปี: ใช้แล้ว / รออนุมัติ / สิทธิ์ / เหลือ
create or replace function leave_balances(p_year int) returns table (
  employee_id uuid, code text, type_name text, quota numeric, used numeric, pending numeric, remaining numeric)
language sql stable security definer set search_path = public as $$
  select e.id, t.code, t.name,
         leave_quota(e.id, t.code, p_year),
         leave_used(e.id, t.id, p_year, array['approved']::approval_status[]),
         leave_used(e.id, t.id, p_year, array['pending']::approval_status[]),
         leave_quota(e.id, t.code, p_year)
           - leave_used(e.id, t.id, p_year, array['approved','pending']::approval_status[])
  from employees e
  join leave_types t on t.company_id = e.company_id and t.code is not null
  where e.company_id = current_company_id()
    and (e.id = current_employee_id() or has_permission('leave.view', e.id)
         or has_permission('leave.approve', e.id) or has_permission('employee.view', e.id))
$$;

create or replace function can_approve(p_emp uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select is_owner() and exists (select 1 from employees where id = p_emp and company_id = current_company_id())
      or (has_permission('leave.approve', p_emp) and p_emp <> current_employee_id())
$$;

-- ยื่นใบลา
create or replace function request_leave(
  p_employee uuid, p_type_code text, p_start date, p_end date,
  p_half_day boolean default false, p_reason text default null, p_attachment text default null,
  p_approve_now boolean default false, p_force boolean default false
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  me uuid := current_employee_id();
  e employees;
  t leave_types;
  half boolean := coalesce(p_half_day, false) and p_start = p_end;
  n int;
  y int;
  q numeric; used numeric; add numeric;
  warnings text[] := '{}';
  approve boolean;
  seq int;
  rid uuid;
  rno text;
  days numeric;
begin
  if me is null then raise exception 'กรุณาเข้าสู่ระบบ'; end if;
  select * into e from employees where id = p_employee and company_id = current_company_id();
  if e.id is null or e.status <> 'active' then raise exception 'ไม่พบพนักงาน'; end if;
  if not ((e.id = me and has_permission('leave.request', me)) or can_approve(e.id)) then
    raise exception 'คุณยื่นใบลาแทนพนักงานคนนี้ไม่ได้';
  end if;
  select * into t from leave_types where company_id = e.company_id and code = p_type_code;
  if t.id is null then raise exception 'กรุณาเลือกประเภทการลา'; end if;
  if p_start is null or p_end is null or p_start > p_end then raise exception 'ช่วงวันที่ไม่ถูกต้อง'; end if;
  if p_end - p_start > 366 then raise exception 'ช่วงวันที่ยาวเกินไป'; end if;

  select count(*) into n from leave_work_dates(e.id, p_start, p_end);
  if n = 0 then raise exception 'ช่วงที่เลือกตรงกับวันหยุดประจำสัปดาห์ทั้งหมด ไม่ต้องยื่นลา'; end if;

  perform 1 from leave_requests
   where employee_id = e.id and status in ('pending', 'approved')
     and start_date <= p_end and end_date >= p_start
   for update;
  if found then
    select request_no into rno from leave_requests
     where employee_id = e.id and status in ('pending', 'approved')
       and start_date <= p_end and end_date >= p_start limit 1;
    raise exception 'มีใบลาในช่วงวันนี้อยู่แล้ว (%)', rno;
  end if;

  for y in select distinct extract(year from d)::int from leave_work_dates(e.id, p_start, p_end) d loop
    q := leave_quota(e.id, t.code, y);
    used := leave_used(e.id, t.id, y, array['approved','pending']::approval_status[]);
    add := leave_days_in_year(e.id, p_start, p_end, half, y);
    if used + add > q then
      warnings := warnings || format('%s ปี %s: ใช้/รอ %s + ครั้งนี้ %s เกินโควต้า %s วัน',
                                     t.name, y + 543, used, add, q);
    end if;
  end loop;
  if array_length(warnings, 1) > 0 and not coalesce(p_force, false) then
    return jsonb_build_object('need_confirm', true, 'warnings', to_jsonb(warnings));
  end if;

  approve := coalesce(p_approve_now, false) and can_approve(e.id);
  days := case when half then 0.5 else n end;
  perform pg_advisory_xact_lock(hashtext('leave_no:' || e.company_id::text));
  select coalesce(max(nullif(regexp_replace(request_no, '\D', '', 'g'), '')::int), 0) + 1 into seq
    from leave_requests where company_id = e.company_id;
  rno := 'L' || lpad(seq::text, 5, '0');

  insert into leave_requests (company_id, employee_id, leave_type_id, start_date, end_date, half_day, days,
                              reason, attachment, status, decided_by, decided_at, decision_note,
                              request_no, requested_by)
  values (e.company_id, e.id, t.id, p_start, p_end, half, days, nullif(trim(p_reason), ''), p_attachment,
          case when approve then 'approved'::approval_status else 'pending'::approval_status end,
          case when approve then me end, case when approve then now() end,
          case when approve then 'อนุมัติทันทีตอนบันทึก' end, rno, me)
  returning id into rid;

  return jsonb_build_object('id', rid, 'request_no', rno, 'days', days,
                            'status', case when approve then 'approved' else 'pending' end,
                            'warnings', to_jsonb(warnings));
end $$;

-- อนุมัติ / ไม่อนุมัติ
create or replace function decide_leave(p_id uuid, p_decision text, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r leave_requests;
begin
  select * into r from leave_requests where id = p_id and company_id = current_company_id() for update;
  if r.id is null then raise exception 'ไม่พบใบลา'; end if;
  if r.status <> 'pending' then raise exception 'ใบลานี้ถูกดำเนินการไปแล้ว'; end if;
  if not can_approve(r.employee_id) then raise exception 'คุณไม่มีสิทธิ์อนุมัติใบลานี้'; end if;
  if p_decision not in ('approved', 'rejected') then raise exception 'คำสั่งไม่ถูกต้อง'; end if;
  update leave_requests
     set status = p_decision::approval_status, decided_by = current_employee_id(), decided_at = now(),
         decision_note = nullif(trim(p_note), '')
   where id = p_id;
end $$;

-- ยกเลิก: เจ้าตัว/ผู้ยื่นยกเลิกได้ตอนรออนุมัติ ผู้อนุมัติยกเลิกได้ทั้งรอและอนุมัติแล้ว
create or replace function cancel_leave(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  r leave_requests;
  me uuid := current_employee_id();
begin
  select * into r from leave_requests where id = p_id and company_id = current_company_id() for update;
  if r.id is null then raise exception 'ไม่พบใบลา'; end if;
  if not ((r.status = 'pending' and (r.employee_id = me or r.requested_by = me))
          or (can_approve(r.employee_id) and r.status in ('pending', 'approved'))) then
    raise exception 'คุณยกเลิกใบลานี้ไม่ได้';
  end if;
  update leave_requests
     set status = 'cancelled',
         decision_note = concat_ws(' | ', decision_note,
                                   'ยกเลิกโดย ' || (select nickname from employees where id = me)
                                   || ' ' || to_char(now() at time zone 'Asia/Bangkok', 'YYYY-MM-DD HH24:MI'))
   where id = p_id;
end $$;

-- ใบลาอ่านได้: เจ้าตัว, ผู้ดูภาพรวม, ผู้อนุมัติ — เขียนผ่านฟังก์ชันด้านบนเท่านั้น
drop policy if exists leave_requests_read on leave_requests;
drop policy if exists leave_requests_write on leave_requests;
drop policy if exists leave_requests_self_insert on leave_requests;
create policy leave_requests_read on leave_requests for select
  using (company_id = current_company_id()
         and (employee_id = current_employee_id() or requested_by = current_employee_id()
              or has_permission('leave.view', employee_id) or has_permission('leave.approve', employee_id)));

-- ---------------------------------------------------------------------
-- 6. ข้อมูลพนักงาน: บันทึกผ่านฟังก์ชัน (founder เท่านั้นที่แก้ข้อมูลเงินได้)
-- ---------------------------------------------------------------------
create or replace function save_employee(p jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  co uuid := current_company_id();
  eid uuid := nullif(p->>'id', '')::uuid;
  main_team uuid := nullif(p->>'team_id', '')::uuid;
  extra uuid[] := coalesce((select array_agg(x::uuid) from jsonb_array_elements_text(coalesce(p->'extra_team_ids', '[]')) x), '{}');
  code text;
  fuel numeric;
begin
  if current_employee_id() is null then raise exception 'กรุณาเข้าสู่ระบบ'; end if;
  if coalesce(trim(p->>'nickname'), '') = '' then raise exception 'กรุณาใส่ชื่อเล่น'; end if;
  if main_team is null or not exists (select 1 from teams where id = main_team and company_id = co) then
    raise exception 'กรุณาเลือกทีม';
  end if;
  extra := array(select unnest(extra) except select main_team);

  if eid is not null then
    if not has_permission('employee.manage', eid) then raise exception 'คุณไม่มีสิทธิ์แก้ไขพนักงานคนนี้'; end if;
  else
    if not (is_owner() or has_company_permission('employee.manage') or exists (
      select 1 from employee_permissions ep where ep.employee_id = current_employee_id()
        and ep.permission = 'employee.manage' and (ep.team_ids && (array[main_team] || extra)))) then
      raise exception 'คุณไม่มีสิทธิ์เพิ่มพนักงาน';
    end if;
    perform pg_advisory_xact_lock(hashtext('emp_code:' || co::text));
    select 'EMP' || lpad((coalesce(max(nullif(regexp_replace(employee_code, '\D', '', 'g'), '')::int), 0) + 1)::text, 3, '0')
      into code from employees where company_id = co;
    insert into employees (company_id, nickname, employee_code, team_id) values (co, trim(p->>'nickname'), code, main_team)
      returning id into eid;
  end if;

  update employees set
    nickname       = trim(p->>'nickname'),
    first_name     = nullif(trim(p->>'first_name'), ''),
    last_name      = nullif(trim(p->>'last_name'), ''),
    team_id        = main_team,
    position_title = nullif(trim(p->>'position_title'), ''),
    start_date     = nullif(p->>'start_date', '')::date,
    days_off       = coalesce((select array_agg(distinct x::smallint order by x::smallint)
                               from jsonb_array_elements_text(coalesce(p->'days_off', '[]')) x
                               where x::int between 0 and 6), '{}'),
    personal_quota = nullif(p->>'personal_quota', '')::numeric,
    vacation_quota = nullif(p->>'vacation_quota', '')::numeric,
    sick_quota     = nullif(p->>'sick_quota', '')::numeric,
    phone          = nullif(trim(p->>'phone'), ''),
    notes          = nullif(p->>'notes', ''),
    updated_at     = now()
  where id = eid;

  delete from employee_teams where employee_id = eid;
  insert into employee_teams select eid, t from unnest(extra) t
    where exists (select 1 from teams where id = t and company_id = co);

  if is_owner() and p ? 'pay' then
    update employees set
      base_salary       = nullif(p#>>'{pay,salary}', '')::numeric,
      other_income      = nullif(p#>>'{pay,other_income}', '')::numeric,
      other_income_note = nullif(p#>>'{pay,other_income_note}', ''),
      benefits          = nullif(p#>>'{pay,benefits}', '')
    where id = eid;
    fuel := nullif(p#>>'{pay,fuel_rate}', '')::numeric;
    if fuel is not null and fuel is distinct from (
         select rate_per_km from fuel_rates where employee_id = eid order by effective_from desc limit 1) then
      insert into fuel_rates (company_id, employee_id, rate_per_km, effective_from)
      values (co, eid, fuel, current_date)
      on conflict (employee_id, effective_from) do update set rate_per_km = excluded.rate_per_km;
    end if;
  end if;
  return eid;
end $$;

create or replace function set_employee_active(p_id uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_permission('employee.manage', p_id) then raise exception 'คุณไม่มีสิทธิ์'; end if;
  if p_id = current_employee_id() then raise exception 'ปิดสถานะของตัวเองไม่ได้'; end if;
  update employees set status = case when p_active then 'active' else 'inactive' end::employee_status,
                       end_date = case when p_active then null else coalesce(end_date, current_date) end,
                       updated_at = now()
   where id = p_id;
end $$;

-- หน้ารายได้ & สวัสดิการ (founder เท่านั้น)
create or replace function payroll_rows(p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_owner() then raise exception 'หน้านี้เปิดได้เฉพาะ founder'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', e.id, 'nickname', e.nickname, 'first_name', e.first_name, 'last_name', e.last_name,
      'team_id', e.team_id, 'position_title', e.position_title, 'start_date', e.start_date,
      'status', e.status, 'days_off', e.days_off,
      'salary', e.base_salary, 'other_income', e.other_income, 'other_income_note', e.other_income_note,
      'benefits', e.benefits,
      'fuel_rate', (select rate_per_km from fuel_rates f where f.employee_id = e.id order by effective_from desc limit 1),
      'leave', (select jsonb_object_agg(b.code, jsonb_build_object('quota', b.quota, 'used', b.used))
                from leave_balances(p_year) b where b.employee_id = e.id)
    ) order by e.employee_code)
    from employees e where e.company_id = current_company_id()), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------
-- 7. จัดการผู้ใช้และสิทธิ์
-- ---------------------------------------------------------------------
create or replace function admin_list_users() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not has_company_permission('roles.manage') then raise exception 'คุณไม่มีสิทธิ์'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'username', p.username, 'display_name', p.display_name, 'status', p.status,
      'created_at', p.created_at, 'last_login_at', p.last_login_at,
      'employee_id', e.id, 'nickname', e.nickname,
      'role_ids', coalesce((select jsonb_agg(role_id) from employee_roles where employee_id = e.id), '[]'),
      'perms', coalesce((select jsonb_object_agg(permission, jsonb_build_object('scope', scope, 'team_ids', team_ids))
                         from employee_permissions where employee_id = e.id), '{}')
    ) order by p.created_at)
    from profiles p left join employees e on e.user_id = p.id
    where p.company_id = current_company_id()), '[]'::jsonb);
end $$;

create or replace function admin_save_user(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  co uuid := current_company_id();
  uid uuid := (p->>'id')::uuid;
  emp uuid := nullif(p->>'employee_id', '')::uuid;
  owner_role uuid;
  makes_owner boolean;
  k text; v jsonb;
begin
  if not has_company_permission('roles.manage') then raise exception 'คุณไม่มีสิทธิ์'; end if;
  if not exists (select 1 from profiles where id = uid and company_id = co) then raise exception 'ไม่พบผู้ใช้'; end if;
  select id into owner_role from roles where company_id = co and is_owner limit 1;
  makes_owner := owner_role is not null and coalesce(p->'role_ids', '[]') ? owner_role::text;
  if (makes_owner or exists (select 1 from employees e join employee_roles er on er.employee_id = e.id
                             where e.user_id = uid and er.role_id = owner_role)) and not is_owner() then
    raise exception 'เฉพาะ founder ที่ตั้งหรือแก้ไขบัญชี founder ได้';
  end if;
  if uid = auth.uid() and (p->>'status') <> 'active' then raise exception 'ปิดบัญชีของตัวเองไม่ได้'; end if;
  if uid = auth.uid() and is_owner() and not makes_owner then raise exception 'ลดสิทธิ์ของตัวเองไม่ได้'; end if;
  if emp is not null and exists (select 1 from employees where id = emp and user_id is not null and user_id <> uid) then
    raise exception 'พนักงานคนนี้มีบัญชีอยู่แล้ว';
  end if;

  update profiles set display_name = coalesce(nullif(trim(p->>'display_name'), ''), display_name),
                      status = (p->>'status')::account_status
   where id = uid;
  update employees set user_id = null where user_id = uid and id is distinct from emp;
  if emp is null then return; end if;
  update employees set user_id = uid where id = emp and company_id = co;

  delete from employee_roles where employee_id = emp;
  insert into employee_roles
    select emp, r::uuid from jsonb_array_elements_text(coalesce(p->'role_ids', '[]')) r
    where exists (select 1 from roles where id = r::uuid and company_id = co);

  delete from employee_permissions where employee_id = emp;
  for k, v in select * from jsonb_each(coalesce(p->'perms', '{}')) loop
    insert into employee_permissions (employee_id, permission, scope, team_ids)
    values (emp, k, v->>'scope',
            coalesce((select array_agg(x::uuid) from jsonb_array_elements_text(coalesce(v->'team_ids', '[]')) x), '{}'));
  end loop;
end $$;

create or replace function admin_add_team(p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare tid uuid;
begin
  if not has_company_permission('roles.manage') then raise exception 'คุณไม่มีสิทธิ์'; end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'กรุณาใส่ชื่อทีม'; end if;
  insert into teams (company_id, name) values (current_company_id(), trim(p_name)) returning id into tid;
  return tid;
exception when unique_violation then raise exception 'มีทีมนี้แล้ว';
end $$;

create or replace function admin_remove_team(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_company_permission('roles.manage') then raise exception 'คุณไม่มีสิทธิ์'; end if;
  if exists (select 1 from employees e where e.status = 'active' and p_id = any (employee_team_ids(e.id))) then
    raise exception 'ยังมีพนักงานอยู่ในทีมนี้ ย้ายทีมก่อนจึงลบได้';
  end if;
  delete from teams where id = p_id and company_id = current_company_id();
end $$;

create or replace function admin_set_team_lead(p_team uuid, p_emp uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_company_permission('roles.manage') then raise exception 'คุณไม่มีสิทธิ์'; end if;
  update teams set lead_employee_id = p_emp where id = p_team and company_id = current_company_id();
end $$;

-- ---------------------------------------------------------------------
-- 8. ให้ anon (ก่อนล็อกอิน) เรียกได้เฉพาะฟังก์ชันที่จำเป็น
-- ---------------------------------------------------------------------
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    revoke execute on all functions in schema public from anon;
    grant execute on function login_email(text), setup_status() to anon;
  end if;
end $$;

-- เปิด view สถานะรับทราบประกาศอีกครั้ง (ถูกลบตอนเปลี่ยนคอลัมน์ display_name)
create view announcement_ack_status with (security_invoker = true) as
select a.id as announcement_id, a.company_id, a.title, a.version, a.ack_due_date,
       e.id as employee_id, e.display_name, e.team_id,
       v.first_viewed_at, k.acknowledged_at,
       (k.acknowledged_at is null and a.ack_due_date is not null
        and a.ack_due_date < current_date) as overdue
from announcements a
join employees e on e.company_id = a.company_id and e.status = 'active'
left join announcement_views v on v.announcement_id = a.id and v.employee_id = e.id
left join announcement_acknowledgements k on k.announcement_id = a.id and k.employee_id = e.id
where a.published_at is not null and a.requires_ack
  and is_announcement_target(a.id, e.id);

create trigger leave_requests_audit after insert or update or delete on leave_requests
  for each row execute function audit_trigger();
create trigger profiles_audit after update on profiles
  for each row execute function audit_trigger();
