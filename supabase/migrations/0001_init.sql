-- =====================================================================
-- HR App — โครงสร้างฐานข้อมูลเริ่มต้น (Supabase / PostgreSQL)
-- อ้างอิง: สเปกแอป HR ร้านหรีดบุญ
--
-- หลักการ
--   1. รองรับหลายธุรกิจ: ทุกตารางมี company_id และ RLS กันข้ามธุรกิจ
--   2. ไม่ฝังค่าธุรกิจในโค้ด: ทีม ตำแหน่ง สถานที่ ประเภทลา หมวดเอกสาร
--      เบี้ย อัตรา และสิทธิ์ เป็นข้อมูลที่ตั้งค่าได้ทั้งหมด
--   3. ค่าที่เปลี่ยนตามเวลา (เวลาทำงาน อัตราค่าน้ำมัน การตั้งค่า) มี
--      effective_from เพื่อให้คำนวณย้อนหลังด้วยค่าที่ถูกต้องของวันนั้น
--   4. บันทึกพนักงานและ audit log แก้หรือลบไม่ได้
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- ชนิดข้อมูล
-- ---------------------------------------------------------------------
create type pay_type            as enum ('monthly', 'daily');
create type employee_status     as enum ('active', 'inactive', 'terminated');
create type permission_scope    as enum ('self', 'team', 'all');
create type work_pattern_type   as enum ('fixed', 'job_based', 'flexible', 'untracked');
create type checkout_mode       as enum ('location', 'last_job', 'standby');
create type approval_status     as enum ('pending', 'approved', 'rejected', 'cancelled');
create type schedule_kind       as enum ('weekly_off', 'morning_shift', 'holiday_work', 'special');
create type trip_kind           as enum ('deliver', 'pickup');
create type allowance_unit      as enum ('per_day', 'per_event', 'per_km', 'wage_multiplier', 'fixed');
create type payslip_line_kind   as enum ('earning', 'deduction', 'info');
create type payroll_run_status  as enum ('draft', 'confirmed', 'paid');
create type doc_access_level    as enum ('none', 'view', 'manage');
create type location_status     as enum ('pending', 'approved', 'archived');

-- ---------------------------------------------------------------------
-- ธุรกิจและการตั้งค่า
-- ---------------------------------------------------------------------
create table companies (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  timezone    text not null default 'Asia/Bangkok',
  created_at  timestamptz not null default now()
);

-- ค่าตั้งค่าทั่วไปแบบ key/value มีวันที่มีผล
-- ตัวอย่าง key: sso.rate, sso.wage_cap, fuel.cost_per_km, standby.near_end_minutes,
--               late.warning_threshold_per_month, checkin.default_radius_m
create table company_settings (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null references companies(id) on delete cascade,
  key             text not null,
  value           jsonb not null,
  effective_from  date not null default current_date,
  note            text,
  created_by      uuid,
  created_at      timestamptz not null default now(),
  unique (company_id, key, effective_from)
);

create table public_holidays (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  holiday_date date not null,
  name        text not null,
  unique (company_id, holiday_date)
);

-- ---------------------------------------------------------------------
-- ทีม ตำแหน่ง พนักงาน
-- ---------------------------------------------------------------------
create table teams (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid not null references companies(id) on delete cascade,
  name             text not null,
  lead_employee_id uuid,                -- FK เพิ่มหลังสร้าง employees
  -- เทมเพลตเวลาทำงานเริ่มต้นของทีม (พนักงานใหม่คัดลอกไปแก้ต่อ)
  default_pattern  jsonb,
  created_at       timestamptz not null default now(),
  unique (company_id, name)
);

create table positions (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid not null references companies(id) on delete cascade,
  team_id          uuid references teams(id) on delete set null,
  name             text not null,
  -- จำนวนคนในตำแหน่งนี้ที่หยุดหรือลาวันเดียวกันได้ (ลาป่วยไม่นับ ดู leave_types)
  max_off_per_day  int not null default 1 check (max_off_per_day >= 0),
  unique (company_id, name)
);

create table employees (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null references companies(id) on delete cascade,
  user_id         uuid unique,          -- auth.users.id เมื่อพนักงานลงทะเบียนแอปแล้ว
  employee_code   text,
  nickname        text not null,
  first_name      text not null,
  last_name       text not null,
  -- ชื่อที่แสดงทุกหน้าจอ: ชื่อเล่น (ชื่อจริง)
  display_name    text generated always as (nickname || ' (' || first_name || ')') stored,
  team_id         uuid references teams(id) on delete set null,
  position_id     uuid references positions(id) on delete set null,
  start_date      date,
  end_date        date,
  status          employee_status not null default 'active',
  pay_type        pay_type not null default 'monthly',
  base_salary     numeric(12,2),        -- รายเดือน
  daily_wage      numeric(12,2),        -- รายวัน
  pvd_rate        numeric(5,2) check (pvd_rate is null or pvd_rate between 0 and 15),
  sso_enrolled    boolean not null default true,
  tax_allowances  jsonb not null default '{}'::jsonb,  -- ลดหย่อนภาษีรายคน
  bank_name       text,
  bank_account    text,                 -- ข้อมูลอ่อนไหว: จำกัดสิทธิ์ผ่าน RLS
  phone           text,
  emergency_contact jsonb,
  created_at      timestamptz not null default now(),
  check (
    (pay_type = 'monthly' and base_salary is not null) or
    (pay_type = 'daily'   and daily_wage  is not null)
  ),
  unique (company_id, employee_code)
);
create index on employees (company_id);
create index on employees (team_id);

alter table teams
  add constraint teams_lead_fk foreign key (lead_employee_id)
  references employees(id) on delete set null;

-- สัญญาจ้าง (ใช้อ้างอิงที่มาของเวลาทำงานและอัตราค่าน้ำมัน)
create table employee_contracts (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  employee_id   uuid not null references employees(id) on delete cascade,
  title         text not null,
  start_date    date not null,
  end_date      date,
  vehicle_type  text,                   -- เช่น มอเตอร์ไซค์ รถกระบะ
  terms         jsonb not null default '{}'::jsonb,
  document_id   uuid,                   -- FK เพิ่มหลังสร้าง employee_documents
  created_at    timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- บทบาทและสิทธิ์
-- รหัสสิทธิ์ (permission) ตัวอย่าง:
--   attendance.view  attendance.approve  leave.view  leave.approve
--   schedule.manage  expense.approve  employee.view  employee.manage
--   review.manage  notes.view  notes.write  payroll.view  payroll.run
--   settings.manage  roles.manage  trips.view  trips.approve  reports.export
-- ---------------------------------------------------------------------
create table roles (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  name        text not null,
  is_owner    boolean not null default false,   -- เจ้าของ: ผ่านทุกสิทธิ์
  unique (company_id, name)
);

create table role_permissions (
  role_id     uuid not null references roles(id) on delete cascade,
  permission  text not null,
  scope       permission_scope not null,
  primary key (role_id, permission)
);

create table employee_roles (
  employee_id uuid not null references employees(id) on delete cascade,
  role_id     uuid not null references roles(id) on delete cascade,
  primary key (employee_id, role_id)
);

-- ---------------------------------------------------------------------
-- เวลาทำงานรายคน (มีวันที่มีผล)
-- ---------------------------------------------------------------------
create table work_patterns (
  id                 uuid primary key default gen_random_uuid(),
  company_id         uuid not null references companies(id) on delete cascade,
  employee_id        uuid not null references employees(id) on delete cascade,
  pattern_type       work_pattern_type not null,
  effective_from     date not null,
  contract_id        uuid references employee_contracts(id) on delete set null,
  grace_minutes      int not null default 0,     -- ผ่อนผันก่อนนับสาย
  flex_window_start  time,                       -- แบบยืดหยุ่น
  flex_window_end    time,
  flex_min_hours_day numeric(4,2),
  flex_min_hours_week numeric(5,2),
  -- แบบปิดตามงาน: เสร็จก่อนเวลาเลิกไม่เกินกี่นาทีจึงปิดที่ปลายทางได้ (null = ใช้ค่าบริษัท)
  near_end_minutes   int,
  allowed_location_types text[],                 -- เช่น {store,temple}
  created_at         timestamptz not null default now(),
  unique (employee_id, effective_from)
);

create table work_pattern_days (
  pattern_id  uuid not null references work_patterns(id) on delete cascade,
  weekday     smallint not null check (weekday between 0 and 6),  -- 0 = อาทิตย์
  start_time  time,
  end_time    time,
  break_minutes int not null default 0,
  is_day_off  boolean not null default false,
  primary key (pattern_id, weekday),
  check (is_day_off or (start_time is not null and end_time is not null))
);

-- ---------------------------------------------------------------------
-- สถานที่เช็คอิน (ร้าน วัด สาขา ไซต์งาน ...)
-- ---------------------------------------------------------------------
create table locations (
  id           uuid primary key default gen_random_uuid(),
  company_id   uuid not null references companies(id) on delete cascade,
  name         text not null,
  location_type text not null,          -- ตั้งเอง เช่น store, temple
  lat          double precision not null,
  lng          double precision not null,
  radius_m     int not null default 100,
  status       location_status not null default 'approved',
  requested_by uuid references employees(id),
  approved_by  uuid references employees(id),
  created_at   timestamptz not null default now()
);
create index on locations (company_id, status);

-- ---------------------------------------------------------------------
-- ลงเวลา
-- ---------------------------------------------------------------------
create table attendance (
  id                uuid primary key default gen_random_uuid(),
  company_id        uuid not null references companies(id) on delete cascade,
  employee_id       uuid not null references employees(id) on delete cascade,
  work_date         date not null,
  pattern_id        uuid references work_patterns(id),
  check_in_at       timestamptz,
  check_in_lat      double precision,
  check_in_lng      double precision,
  check_in_location_id uuid references locations(id),
  check_in_photo    text,               -- path ใน storage
  check_out_at      timestamptz,
  check_out_lat     double precision,
  check_out_lng     double precision,
  check_out_location_id uuid references locations(id),
  checkout_mode     checkout_mode,
  late_minutes      int not null default 0,
  early_leave_minutes int not null default 0,
  over_end_minutes  int not null default 0,   -- เลยเวลาเลิกงาน (เก็บเป็นหลักฐาน)
  mock_location_detected boolean not null default false,
  standby_override_by uuid references employees(id),  -- ผู้จัดการอนุมัติให้กลับก่อน
  created_at        timestamptz not null default now(),
  unique (employee_id, work_date)
);
create index on attendance (company_id, work_date);

create table attendance_corrections (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null references companies(id) on delete cascade,
  attendance_id   uuid references attendance(id) on delete cascade,
  employee_id     uuid not null references employees(id) on delete cascade,
  work_date       date not null,
  requested_check_in  timestamptz,
  requested_check_out timestamptz,
  reason          text not null,
  status          approval_status not null default 'pending',
  decided_by      uuid references employees(id),
  decided_at      timestamptz,
  created_at      timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- ตารางงาน
-- ---------------------------------------------------------------------
create table schedule_entries (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  employee_id   uuid not null references employees(id) on delete cascade,
  entry_date    date not null,
  kind          schedule_kind not null,
  allowance_rule_id uuid,               -- FK เพิ่มหลังสร้าง allowance_rules
  note          text,
  created_by    uuid references employees(id),
  created_at    timestamptz not null default now(),
  unique (employee_id, entry_date, kind)
);
create index on schedule_entries (company_id, entry_date);

-- ---------------------------------------------------------------------
-- ลางาน
-- ---------------------------------------------------------------------
create table leave_types (
  id                 uuid primary key default gen_random_uuid(),
  company_id         uuid not null references companies(id) on delete cascade,
  name               text not null,
  is_paid            boolean not null default true,
  counts_toward_clash boolean not null default true,  -- ลาป่วย = false
  requires_attachment_after_days int,                 -- ลาป่วยเกิน 3 วันขอใบรับรองแพทย์
  unique (company_id, name)
);

create table leave_balances (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  employee_id   uuid not null references employees(id) on delete cascade,
  leave_type_id uuid not null references leave_types(id) on delete cascade,
  year          int not null,
  quota_days    numeric(5,1) not null,
  carried_over  numeric(5,1) not null default 0,
  unique (employee_id, leave_type_id, year)
);

create table leave_requests (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  employee_id   uuid not null references employees(id) on delete cascade,
  leave_type_id uuid not null references leave_types(id),
  start_date    date not null,
  end_date      date not null,
  half_day      boolean not null default false,
  days          numeric(5,1) not null check (days > 0),
  reason        text,
  attachment    text,
  status        approval_status not null default 'pending',
  decided_by    uuid references employees(id),
  decided_at    timestamptz,
  decision_note text,
  created_at    timestamptz not null default now(),
  check (end_date >= start_date)
);
create index on leave_requests (company_id, start_date, end_date);

-- วันลาคงเหลือ = โควตา + ยกมา - ที่อนุมัติแล้วในปีนั้น
create view leave_balance_summary with (security_invoker = true) as
select b.company_id, b.employee_id, b.leave_type_id, b.year,
       b.quota_days + b.carried_over as entitled,
       coalesce(sum(r.days) filter (where r.status = 'approved'), 0) as used,
       b.quota_days + b.carried_over
         - coalesce(sum(r.days) filter (where r.status = 'approved'), 0) as remaining
from leave_balances b
left join leave_requests r
  on r.employee_id = b.employee_id
 and r.leave_type_id = b.leave_type_id
 and extract(year from r.start_date) = b.year
group by b.id;

-- ---------------------------------------------------------------------
-- เบี้ยและเงินพิเศษ (กฎตั้งเองได้)
-- ตัวอย่าง: เบี้ยเข้าเช้า per_day 150, ทำงานวันนักขัตฤกษ์ wage_multiplier 1.0
-- ---------------------------------------------------------------------
create table allowance_rules (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  code        text not null,            -- เช่น morning_shift, holiday_work
  name        text not null,
  unit        allowance_unit not null,
  amount      numeric(12,2) not null,
  conditions  jsonb not null default '{}'::jsonb,  -- เช่น {"requires_checkin_before":"09:00"}
  taxable     boolean not null default true,
  sso_wage    boolean not null default false,      -- นับเป็นค่าจ้างสำหรับประกันสังคมไหม
  effective_from date not null default current_date,
  active      boolean not null default true,
  unique (company_id, code, effective_from)
);

alter table schedule_entries
  add constraint schedule_allowance_fk foreign key (allowance_rule_id)
  references allowance_rules(id) on delete set null;

-- ---------------------------------------------------------------------
-- ค่าน้ำมันและเที่ยววิ่ง
-- ---------------------------------------------------------------------
-- อัตราพื้นฐานรายคน ตามสัญญาและประเภทรถ
create table fuel_rates (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null references companies(id) on delete cascade,
  employee_id     uuid not null references employees(id) on delete cascade,
  contract_id     uuid references employee_contracts(id) on delete set null,
  vehicle_type    text,
  rate_per_km     numeric(8,2) not null,
  effective_from  date not null,
  unique (employee_id, effective_from)
);

-- ส่วนเพิ่มหรือลดชั่วคราวเป็นช่วงวันที่ เลือกเป้าหมายได้ 1 อย่าง
create table fuel_rate_adjustments (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  employee_id   uuid references employees(id) on delete cascade,
  team_id       uuid references teams(id) on delete cascade,
  vehicle_type  text,
  start_date    date not null,
  end_date      date not null,
  delta_per_km  numeric(8,2) not null,
  reason        text not null,
  created_by    uuid references employees(id),
  created_at    timestamptz not null default now(),
  check (end_date >= start_date),
  check (num_nonnulls(employee_id, team_id, vehicle_type) <= 1)
);

create table trips (
  id               uuid primary key default gen_random_uuid(),
  company_id       uuid not null references companies(id) on delete cascade,
  employee_id      uuid not null references employees(id) on delete cascade,
  trip_date        date not null,
  location_id      uuid not null references locations(id),
  kind             trip_kind not null,
  km               numeric(8,2) not null check (km > 0),
  km_source        text not null default 'manual_google_maps',  -- ภายหลัง: app_route, order_system
  route_screenshot text,
  closed_at        timestamptz,
  closed_lat       double precision,
  closed_lng       double precision,
  -- ค่าที่ใช้คำนวณจริง เก็บไว้ ณ เวลาคำนวณ
  rate_applied     numeric(8,2),
  cost_per_km_applied numeric(8,2),
  flagged          boolean not null default false,
  flag_reason      text,
  status           approval_status not null default 'pending',
  decided_by       uuid references employees(id),
  external_order_ref text,              -- ภายหลังเชื่อมระบบสั่งหรีด
  created_at       timestamptz not null default now()
);
create index on trips (company_id, trip_date);
create index on trips (employee_id, trip_date);

-- ---------------------------------------------------------------------
-- เบิกค่าใช้จ่าย
-- ---------------------------------------------------------------------
create table expense_claims (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  employee_id   uuid not null references employees(id) on delete cascade,
  claim_date    date not null,
  category      text not null,
  amount        numeric(12,2) not null check (amount > 0),
  receipt_photo text not null,
  note          text,
  status        approval_status not null default 'pending',
  pay_method    text not null default 'payroll',   -- payroll | cash
  payroll_run_id uuid,
  created_at    timestamptz not null default now()
);

-- อนุมัติหลายขั้น (ใช้ร่วมกันได้ทั้งลา เบิก แก้เวลา เที่ยววิ่ง)
create table approval_steps (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  subject_table text not null,
  subject_id    uuid not null,
  step_no       int not null,
  approver_role_id uuid references roles(id),
  approver_id   uuid references employees(id),
  status        approval_status not null default 'pending',
  decided_at    timestamptz,
  note          text,
  unique (subject_table, subject_id, step_no)
);

-- ---------------------------------------------------------------------
-- เงินเดือน
-- ---------------------------------------------------------------------
create table payroll_runs (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  period_start  date not null,
  period_end    date not null,
  pay_date      date,
  status        payroll_run_status not null default 'draft',
  confirmed_by  uuid references employees(id),
  confirmed_at  timestamptz,
  created_at    timestamptz not null default now(),
  unique (company_id, period_start, period_end)
);

alter table expense_claims
  add constraint expense_payroll_fk foreign key (payroll_run_id)
  references payroll_runs(id) on delete set null;

create table payslips (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  payroll_run_id uuid not null references payroll_runs(id) on delete cascade,
  employee_id   uuid not null references employees(id),
  -- ชื่อเต็มตามบัตร ณ วันออกสลิป (สลิปไม่ใช้ชื่อเล่น)
  legal_name    text not null,
  gross         numeric(12,2) not null default 0,
  total_deduction numeric(12,2) not null default 0,
  net           numeric(12,2) not null default 0,
  pdf_path      text,
  unique (payroll_run_id, employee_id)
);

create table payslip_lines (
  id          uuid primary key default gen_random_uuid(),
  payslip_id  uuid not null references payslips(id) on delete cascade,
  kind        payslip_line_kind not null,
  code        text not null,     -- salary, fuel_cost, fuel_profit, morning_shift, sso, wht, pvd ...
  label       text not null,
  quantity    numeric(12,2),
  rate        numeric(12,2),
  amount      numeric(12,2) not null,
  sort_order  int not null default 0
);

-- ---------------------------------------------------------------------
-- ประเมินผล
-- ---------------------------------------------------------------------
create table review_templates (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  name        text not null,
  team_id     uuid references teams(id) on delete set null,
  scale_min   int not null default 1,
  scale_max   int not null default 5,
  active      boolean not null default true
);

create table review_criteria (
  id          uuid primary key default gen_random_uuid(),
  template_id uuid not null references review_templates(id) on delete cascade,
  name        text not null,
  description text,
  weight_pct  numeric(5,2) not null check (weight_pct between 0 and 100),
  metric_source text,              -- เช่น attendance.late_count (ดึงข้อมูลประกอบ)
  sort_order  int not null default 0
);

create table reviews (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  template_id uuid not null references review_templates(id),
  employee_id uuid not null references employees(id) on delete cascade,
  reviewer_id uuid not null references employees(id),
  period_label text not null,
  total_score numeric(6,2),
  comment     text,
  created_at  timestamptz not null default now()
);

create table review_scores (
  review_id   uuid not null references reviews(id) on delete cascade,
  criterion_id uuid not null references review_criteria(id),
  score       numeric(4,1) not null,
  note        text,
  primary key (review_id, criterion_id)
);

-- ---------------------------------------------------------------------
-- บันทึกพนักงาน (เพิ่มได้อย่างเดียว)
-- ---------------------------------------------------------------------
create table employee_notes (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  employee_id uuid not null references employees(id) on delete cascade,
  author_id   uuid not null references employees(id),
  body        text not null,
  corrects_note_id uuid references employee_notes(id),  -- แก้ไขโดยเพิ่มบันทึกใหม่
  is_system_flag boolean not null default false,       -- ธงจากระบบ เช่น ลาป่วยติดวันหยุด
  created_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- เอกสารพนักงาน
-- ---------------------------------------------------------------------
create table document_categories (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  name        text not null,
  has_expiry  boolean not null default false,
  expiry_alert_days int,
  employee_can_view_own boolean not null default false,
  allow_download boolean not null default true,
  unique (company_id, name)
);

-- สิทธิ์ต่อหมวดตามบทบาท
create table document_category_access (
  category_id uuid not null references document_categories(id) on delete cascade,
  role_id     uuid not null references roles(id) on delete cascade,
  level       doc_access_level not null,
  scope       permission_scope not null default 'all',
  primary key (category_id, role_id)
);

-- สิทธิ์เพิ่มรายคน (มีวันหมดอายุได้)
create table document_access_grants (
  id            uuid primary key default gen_random_uuid(),
  company_id    uuid not null references companies(id) on delete cascade,
  category_id   uuid not null references document_categories(id) on delete cascade,
  grantee_id    uuid not null references employees(id) on delete cascade,
  subject_team_id uuid references teams(id) on delete cascade,  -- null = ทุกคน
  level         doc_access_level not null,
  expires_at    timestamptz,
  granted_by    uuid references employees(id),
  created_at    timestamptz not null default now()
);

create table employee_documents (
  id           uuid primary key default gen_random_uuid(),
  company_id   uuid not null references companies(id) on delete cascade,
  employee_id  uuid not null references employees(id) on delete cascade,
  category_id  uuid not null references document_categories(id),
  title        text not null,
  storage_path text not null,           -- bucket ส่วนตัว 'employee-docs'
  version      int not null default 1,
  replaces_id  uuid references employee_documents(id),
  expires_on   date,
  uploaded_by  uuid references employees(id),
  status       approval_status not null default 'approved',  -- พนักงานอัปโหลดเอง = pending
  deleted_at   timestamptz,             -- ลบแบบซ่อน ลบจริงเฉพาะเจ้าของ
  created_at   timestamptz not null default now()
);

alter table employee_contracts
  add constraint contract_document_fk foreign key (document_id)
  references employee_documents(id) on delete set null;

create table document_access_log (
  id          bigint generated always as identity primary key,
  company_id  uuid not null references companies(id) on delete cascade,
  document_id uuid not null references employee_documents(id) on delete cascade,
  actor_id    uuid references employees(id),
  action      text not null check (action in ('view', 'download', 'upload', 'delete')),
  at          timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Audit log (เพิ่มได้อย่างเดียว)
-- ---------------------------------------------------------------------
create table audit_log (
  id          bigint generated always as identity primary key,
  company_id  uuid not null,
  actor_user  uuid,
  table_name  text not null,
  row_id      uuid,
  action      text not null,
  old_data    jsonb,
  new_data    jsonb,
  at          timestamptz not null default now()
);
create index on audit_log (company_id, at desc);

create or replace function audit_trigger() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  o jsonb;
  n jsonb;
  r jsonb;
begin
  if tg_op in ('UPDATE', 'DELETE') then o := to_jsonb(old); end if;
  if tg_op in ('INSERT', 'UPDATE') then n := to_jsonb(new); end if;
  r := coalesce(n, o);
  insert into audit_log (company_id, actor_user, table_name, row_id, action, old_data, new_data)
  values ((r->>'company_id')::uuid, auth.uid(), tg_table_name, (r->>'id')::uuid, tg_op, o, n);
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;

-- ตารางสำคัญที่ต้องเก็บประวัติการแก้ไข
do $$
declare t text;
begin
  foreach t in array array[
    'employees','work_patterns','attendance','fuel_rates','fuel_rate_adjustments',
    'allowance_rules','company_settings','payroll_runs','payslips'
  ] loop
    execute format(
      'create trigger %I after insert or update or delete on %I
         for each row execute function audit_trigger()', t || '_audit', t);
  end loop;
end $$;

-- =====================================================================
-- ฟังก์ชันสิทธิ์
-- =====================================================================
create or replace function current_employee_id() returns uuid
language sql stable security definer set search_path = public as $$
  select id from employees where user_id = auth.uid() and status = 'active' limit 1
$$;

create or replace function current_company_id() returns uuid
language sql stable security definer set search_path = public as $$
  select company_id from employees where user_id = auth.uid() and status = 'active' limit 1
$$;

create or replace function is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from employee_roles er join roles r on r.id = er.role_id
    where er.employee_id = current_employee_id() and r.is_owner
  )
$$;

-- มีสิทธิ์ทำ perm กับข้อมูลของพนักงาน subject หรือไม่
-- scope: self = ตัวเอง, team = ทีมที่ตัวเองเป็นหัวหน้า, all = ทั้งธุรกิจ
create or replace function has_permission(perm text, subject uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select
    is_owner() and exists (select 1 from employees e where e.id = subject and e.company_id = current_company_id())
    or exists (
      select 1
      from employee_roles er
      join role_permissions rp on rp.role_id = er.role_id and rp.permission = perm
      join employees s on s.id = subject and s.company_id = current_company_id()
      where er.employee_id = current_employee_id()
        and (
          rp.scope = 'all'
          or (rp.scope = 'self' and s.id = current_employee_id())
          or (rp.scope = 'team' and (
                s.id = current_employee_id()
                or exists (select 1 from teams t
                           where t.id = s.team_id and t.lead_employee_id = current_employee_id())
              ))
        )
    )
$$;

-- สิทธิ์ระดับธุรกิจ (ไม่ผูกกับพนักงานคนใด) เช่น settings.manage
create or replace function has_company_permission(perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select is_owner() or exists (
    select 1 from employee_roles er
    join role_permissions rp on rp.role_id = er.role_id
    where er.employee_id = current_employee_id()
      and rp.permission = perm and rp.scope = 'all'
  )
$$;

-- สิทธิ์เปิดเอกสาร: ตามบทบาทต่อหมวด + สิทธิ์เพิ่มรายคน + เจ้าตัวดูของตัวเอง
create or replace function document_access(doc_category uuid, subject uuid) returns doc_access_level
language sql stable security definer set search_path = public as $$
  with s as (select id, team_id, company_id from employees where id = subject),
  levels as (
    select 'manage'::doc_access_level as lvl where is_owner()
      and exists (select 1 from s where s.company_id = current_company_id())
    union all
    select a.level from document_category_access a
      join employee_roles er on er.role_id = a.role_id and er.employee_id = current_employee_id()
      join s on true
      where a.category_id = doc_category and s.company_id = current_company_id()
        and (a.scope = 'all'
             or (a.scope = 'self' and s.id = current_employee_id())
             or (a.scope = 'team' and exists (select 1 from teams t
                   where t.id = s.team_id and t.lead_employee_id = current_employee_id())))
    union all
    select g.level from document_access_grants g join s on true
      where g.category_id = doc_category and g.grantee_id = current_employee_id()
        and (g.expires_at is null or g.expires_at > now())
        and (g.subject_team_id is null or g.subject_team_id = s.team_id)
    union all
    select 'view'::doc_access_level from document_categories c
      where c.id = doc_category and c.employee_can_view_own and subject = current_employee_id()
  )
  select coalesce(max(lvl), 'none') from levels
$$;

-- =====================================================================
-- Row Level Security
-- =====================================================================

-- ตารางตั้งค่าระดับธุรกิจ: ทุกคนในธุรกิจอ่านได้ แก้ได้เมื่อมี settings.manage
do $$
declare t text;
begin
  foreach t in array array[
    'teams','positions','locations','leave_types','allowance_rules',
    'public_holidays','document_categories','review_templates'
  ] loop
    execute format('alter table %I enable row level security', t);
    execute format($p$create policy %I on %I for select
                     using (company_id = current_company_id())$p$, t || '_read', t);
    execute format($p$create policy %I on %I for all
                     using (company_id = current_company_id() and has_company_permission('settings.manage'))
                     with check (company_id = current_company_id() and has_company_permission('settings.manage'))$p$,
                   t || '_manage', t);
  end loop;
end $$;

-- ขอเพิ่มสถานที่ใหม่ (เช่น วัดใหม่) ได้ทุกคน สถานะ pending
create policy locations_request on locations for insert
  with check (company_id = current_company_id() and status = 'pending'
              and requested_by = current_employee_id());

-- การตั้งค่าที่อ่อนไหว: เฉพาะคนมี settings.manage
alter table company_settings enable row level security;
create policy company_settings_rw on company_settings for all
  using (company_id = current_company_id() and has_company_permission('settings.manage'))
  with check (company_id = current_company_id() and has_company_permission('settings.manage'));

alter table companies enable row level security;
create policy companies_read on companies for select using (id = current_company_id());
create policy companies_owner on companies for update using (id = current_company_id() and is_owner());

-- บทบาทและสิทธิ์
alter table roles enable row level security;
create policy roles_read on roles for select using (company_id = current_company_id());
create policy roles_manage on roles for all
  using (company_id = current_company_id() and has_company_permission('roles.manage'))
  with check (company_id = current_company_id() and has_company_permission('roles.manage'));

alter table role_permissions enable row level security;
create policy role_permissions_read on role_permissions for select
  using (exists (select 1 from roles r where r.id = role_id and r.company_id = current_company_id()));
create policy role_permissions_manage on role_permissions for all
  using (has_company_permission('roles.manage')
         and exists (select 1 from roles r where r.id = role_id and r.company_id = current_company_id()))
  with check (has_company_permission('roles.manage')
         and exists (select 1 from roles r where r.id = role_id and r.company_id = current_company_id()));

alter table employee_roles enable row level security;
create policy employee_roles_read on employee_roles for select
  using (exists (select 1 from employees e where e.id = employee_id and e.company_id = current_company_id()));
create policy employee_roles_manage on employee_roles for all
  using (has_company_permission('roles.manage')
         and exists (select 1 from employees e where e.id = employee_id and e.company_id = current_company_id()))
  with check (has_company_permission('roles.manage')
         and exists (select 1 from employees e where e.id = employee_id and e.company_id = current_company_id()));

-- พนักงาน: ทุกคนเห็นรายชื่อในธุรกิจผ่าน view employee_directory
-- ตารางเต็ม (เงินเดือน บัญชี) เห็นตามสิทธิ์ employee.view
alter table employees enable row level security;
create policy employees_read on employees for select
  using (has_permission('employee.view', id) or id = current_employee_id());
create policy employees_manage on employees for all
  using (company_id = current_company_id() and has_permission('employee.manage', id))
  with check (company_id = current_company_id() and has_company_permission('employee.manage'));

create view employee_directory as
select id, company_id, display_name, nickname, first_name, team_id, position_id, status
from employees
where company_id = current_company_id();

-- ตารางข้อมูลรายพนักงาน: ดูตามสิทธิ์ *.view, เจ้าตัวสร้างของตัวเองได้,
-- อนุมัติหรือแก้ตามสิทธิ์ *.approve / *.manage
do $$
declare
  r record;
begin
  for r in select * from (values
    ('attendance',             'attendance.view', 'attendance.approve', true),
    ('attendance_corrections', 'attendance.view', 'attendance.approve', true),
    ('leave_requests',         'leave.view',      'leave.approve',      true),
    ('leave_balances',         'leave.view',      'leave.approve',      false),
    ('schedule_entries',       'schedule.view',   'schedule.manage',    false),
    ('work_patterns',          'schedule.view',   'schedule.manage',    false),
    ('trips',                  'trips.view',      'trips.approve',      true),
    ('expense_claims',         'expense.view',    'expense.approve',    true),
    ('fuel_rates',             'payroll.view',    'payroll.run',        false),
    ('employee_contracts',     'employee.view',   'employee.manage',    false),
    ('reviews',                'review.view',     'review.manage',      false),
    ('payslips',               'payroll.view',    'payroll.run',        false)
  ) as v(tbl, view_perm, write_perm, self_insert) loop
    execute format('alter table %I enable row level security', r.tbl);
    execute format($p$create policy %I on %I for select
                     using (company_id = current_company_id()
                            and (employee_id = current_employee_id() or has_permission(%L, employee_id)))$p$,
                   r.tbl || '_read', r.tbl, r.view_perm);
    execute format($p$create policy %I on %I for all
                     using (company_id = current_company_id() and has_permission(%L, employee_id))
                     with check (company_id = current_company_id() and has_permission(%L, employee_id))$p$,
                   r.tbl || '_write', r.tbl, r.write_perm, r.write_perm);
    if r.self_insert then
      execute format($p$create policy %I on %I for insert
                       with check (company_id = current_company_id() and employee_id = current_employee_id())$p$,
                     r.tbl || '_self_insert', r.tbl);
    end if;
  end loop;
end $$;

-- ลงเวลาของตัวเอง: แก้แถวของวันนี้ได้ (เช็คเอาท์) แต่แก้ย้อนหลังต้องยื่นขอแก้เวลา
-- TODO ขั้นถัดไป: ย้ายการเช็คอิน/เอาท์ไปทำผ่านฟังก์ชันฝั่งเซิร์ฟเวอร์ที่ตรวจพิกัดและ
-- คำนวณนาทีสายเอง แล้วถอนสิทธิ์ insert/update ตรงของพนักงาน กันการแก้ late_minutes เอง
create policy attendance_self_checkout on attendance for update
  using (employee_id = current_employee_id() and work_date = current_date)
  with check (employee_id = current_employee_id() and work_date = current_date);

-- สลิปเงินเดือนที่ยังไม่ยืนยัน พนักงานไม่เห็น
create policy payslips_hide_draft on payslips as restrictive for select
  using (
    has_company_permission('payroll.view')        -- ฝ่ายเงินเดือนเห็นร่างได้ (ต้องเป็นขอบเขต all)
    or has_company_permission('payroll.run')
    or exists (select 1 from payroll_runs pr where pr.id = payroll_run_id and pr.status <> 'draft')
  );

alter table payslip_lines enable row level security;
create policy payslip_lines_read on payslip_lines for select
  using (exists (select 1 from payslips p where p.id = payslip_id));  -- ผ่าน RLS ของ payslips
create policy payslip_lines_write on payslip_lines for all
  using (exists (select 1 from payslips p where p.id = payslip_id and has_permission('payroll.run', p.employee_id)))
  with check (exists (select 1 from payslips p where p.id = payslip_id and has_permission('payroll.run', p.employee_id)));

alter table payroll_runs enable row level security;
create policy payroll_runs_read on payroll_runs for select using (company_id = current_company_id());
create policy payroll_runs_manage on payroll_runs for all
  using (company_id = current_company_id() and has_company_permission('payroll.run'))
  with check (company_id = current_company_id() and has_company_permission('payroll.run'));

alter table fuel_rate_adjustments enable row level security;
create policy fuel_adj_read on fuel_rate_adjustments for select
  using (company_id = current_company_id()
         and (employee_id = current_employee_id() or has_company_permission('payroll.view')));
create policy fuel_adj_manage on fuel_rate_adjustments for all
  using (company_id = current_company_id() and has_company_permission('payroll.run'))
  with check (company_id = current_company_id() and has_company_permission('payroll.run'));

alter table approval_steps enable row level security;
create policy approval_steps_read on approval_steps for select using (company_id = current_company_id());
create policy approval_steps_decide on approval_steps for update
  using (company_id = current_company_id()
         and (approver_id = current_employee_id()
              or exists (select 1 from employee_roles er
                         where er.employee_id = current_employee_id() and er.role_id = approver_role_id)));

alter table review_criteria enable row level security;
create policy review_criteria_read on review_criteria for select
  using (exists (select 1 from review_templates t where t.id = template_id and t.company_id = current_company_id()));
create policy review_criteria_manage on review_criteria for all
  using (has_company_permission('review.manage')
         and exists (select 1 from review_templates t where t.id = template_id and t.company_id = current_company_id()))
  with check (has_company_permission('review.manage')
         and exists (select 1 from review_templates t where t.id = template_id and t.company_id = current_company_id()));

alter table review_scores enable row level security;
create policy review_scores_read on review_scores for select
  using (exists (select 1 from reviews r where r.id = review_id));  -- ผ่าน RLS ของ reviews
create policy review_scores_write on review_scores for all
  using (exists (select 1 from reviews r where r.id = review_id and has_permission('review.manage', r.employee_id)))
  with check (exists (select 1 from reviews r where r.id = review_id and has_permission('review.manage', r.employee_id)));

alter table work_pattern_days enable row level security;
create policy work_pattern_days_read on work_pattern_days for select
  using (exists (select 1 from work_patterns p where p.id = pattern_id));  -- ผ่าน RLS ของ work_patterns
create policy work_pattern_days_write on work_pattern_days for all
  using (exists (select 1 from work_patterns p where p.id = pattern_id and has_permission('schedule.manage', p.employee_id)))
  with check (exists (select 1 from work_patterns p where p.id = pattern_id and has_permission('schedule.manage', p.employee_id)));

-- บันทึกพนักงาน: พนักงานไม่เห็นบันทึกของตัวเอง, เพิ่มได้อย่างเดียว ไม่มี update/delete
alter table employee_notes enable row level security;
create policy employee_notes_read on employee_notes for select
  using (company_id = current_company_id() and employee_id <> current_employee_id()
         and has_permission('notes.view', employee_id));
create policy employee_notes_insert on employee_notes for insert
  with check (company_id = current_company_id() and author_id = current_employee_id()
              and employee_id <> current_employee_id()
              and has_permission('notes.write', employee_id));

-- เอกสาร
alter table document_category_access enable row level security;
create policy doc_cat_access_read on document_category_access for select
  using (exists (select 1 from document_categories c where c.id = category_id and c.company_id = current_company_id()));
create policy doc_cat_access_manage on document_category_access for all
  using (is_owner() and exists (select 1 from document_categories c where c.id = category_id and c.company_id = current_company_id()))
  with check (is_owner() and exists (select 1 from document_categories c where c.id = category_id and c.company_id = current_company_id()));

alter table document_access_grants enable row level security;
create policy doc_grants_owner on document_access_grants for all
  using (company_id = current_company_id() and is_owner())
  with check (company_id = current_company_id() and is_owner());
create policy doc_grants_own_read on document_access_grants for select
  using (grantee_id = current_employee_id());

alter table employee_documents enable row level security;
create policy employee_documents_read on employee_documents for select
  using (company_id = current_company_id() and deleted_at is null
         and document_access(category_id, employee_id) in ('view', 'manage'));
create policy employee_documents_manage on employee_documents for insert
  with check (company_id = current_company_id()
              and (document_access(category_id, employee_id) = 'manage'
                   or (employee_id = current_employee_id() and status = 'pending')));
create policy employee_documents_update on employee_documents for update
  using (company_id = current_company_id() and document_access(category_id, employee_id) = 'manage')
  with check (company_id = current_company_id() and (deleted_at is null or is_owner()));
-- ลบจริงได้เฉพาะเจ้าของ
create policy employee_documents_delete on employee_documents for delete
  using (company_id = current_company_id() and is_owner());

alter table document_access_log enable row level security;
create policy doc_log_insert on document_access_log for insert
  with check (company_id = current_company_id() and actor_id = current_employee_id());
create policy doc_log_owner_read on document_access_log for select
  using (company_id = current_company_id() and is_owner());

-- audit log: เจ้าของอ่านได้ ไม่มีใครแก้หรือลบผ่าน API
alter table audit_log enable row level security;
create policy audit_owner_read on audit_log for select
  using (company_id = current_company_id() and is_owner());
