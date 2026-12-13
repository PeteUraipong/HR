-- =====================================================================
-- ค่าเริ่มต้นของร้านหรีดบุญ (ใช้เป็นแม่แบบให้ธุรกิจใหม่คัดลอกได้)
-- รันหลัง 0001_init.sql ด้วยสิทธิ์ service role / superuser
-- ค่าทุกตัวแก้ได้ภายหลังในหน้าตั้งค่าของแอป
-- =====================================================================

do $$
declare
  c uuid;
  t_delivery uuid; t_face uuid; t_flower uuid; t_docs uuid; t_admin uuid; t_mgmt uuid;
  r_staff uuid; r_lead uuid; r_mgr uuid; r_hr uuid; r_fin uuid; r_owner uuid;
  cat uuid;
begin
  insert into companies (name) values ('ร้านหรีดบุญ') returning id into c;

  -- ---------------- การตั้งค่า (มีวันที่มีผล) ----------------
  insert into company_settings (company_id, key, value, effective_from, note) values
    (c, 'sso.rate',                         '0.05',  '2026-01-01', 'ประกันสังคม ม.33 ฝั่งลูกจ้าง — ให้ผู้ทำบัญชียืนยัน'),
    (c, 'sso.wage_cap',                     '17500', '2026-01-01', 'เพดานค่าจ้างปี 2569–2571 — ให้ผู้ทำบัญชียืนยัน'),
    (c, 'fuel.cost_per_km',                 '3',     '2026-01-01', 'ต้นทุนน้ำมัน ส่วนที่เกินจากนี้คือกำไรค่าน้ำมัน'),
    (c, 'fuel.default_rate_per_km',         '5',     '2026-01-01', 'อัตราเริ่มต้นสำหรับพนักงานใหม่'),
    (c, 'standby.near_end_minutes',         '120',   '2026-01-01', 'เสร็จก่อนเวลาเลิกไม่เกินนี้ ปิดที่วัดได้'),
    (c, 'late.warning_threshold_per_month', '3',     '2026-01-01', 'สายถึงจำนวนนี้ แจ้งผู้จัดการพร้อมร่างใบเตือน'),
    (c, 'late.deduct_pay',                  'false', '2026-01-01', 'ยังไม่หักเงินมาสาย'),
    (c, 'overtime.pay_after_end',           'false', '2026-01-01', 'งานเสร็จช้ายังไม่มีค่าล่วงเวลา'),
    (c, 'checkin.default_radius_m',         '100',   '2026-01-01', null),
    (c, 'checkin.require_selfie',           'true',  '2026-01-01', null),
    (c, 'trips.km_deviation_flag_pct',      '20',    '2026-01-01', 'ระยะต่างจากค่าเฉลี่ยเดิมเกินนี้ ตั้งธง');

  -- ---------------- ทีม (ตามต้นแบบระบบลางาน) ----------------
  insert into teams (company_id, name, default_pattern) values
    (c, 'ผู้บริหาร', '{"type":"fixed","start":"08:30","end":"17:30","locations":["store"]}')
    returning id into t_mgmt;
  insert into teams (company_id, name, default_pattern) values
    (c, 'ทีมจัดส่ง', '{"type":"job_based","start":"11:00","end":"17:30","locations":["store","temple"]}')
    returning id into t_delivery;
  insert into teams (company_id, name, default_pattern) values
    (c, 'ทีม admin', '{"type":"untracked","window_start":"08:00","window_end":"20:00"}')
    returning id into t_admin;
  insert into teams (company_id, name, default_pattern) values
    (c, 'ทีมจัดเตรียมหรีด', '{"type":"fixed","start":"09:00","end":"17:30","locations":["store"]}')
    returning id into t_face;
  insert into teams (company_id, name, default_pattern) values
    (c, 'ทีมสร้างและซ่อมแซมหรีด', '{"type":"fixed","start":"09:00","end":"17:30","locations":["store"]}')
    returning id into t_flower;
  insert into teams (company_id, name, default_pattern) values
    (c, 'ทีมอื่นๆ', '{"type":"fixed","locations":["store"]}')
    returning id into t_docs;

  -- ---------------- พนักงานตั้งต้น (ชื่อเล่น, ทีมหลัก, ตำแหน่ง) ----------------
  insert into employees (company_id, employee_code, nickname, team_id, position_title)
  select c, 'EMP' || lpad(n::text, 3, '0'), x.nick, x.team, x.pos
  from (values
    (1,  'พีท',      t_mgmt,     'เจ้าของ'),
    (2,  'ปา',       t_mgmt,     'เจ้าของ'),
    (3,  'เจมส์',     t_mgmt,     'ผู้จัดการ'),
    (4,  'บู',        t_delivery, 'หัวหน้าทีมจัดส่ง'),
    (5,  'ว่าน',      t_delivery, 'ทีมจัดส่ง'),
    (6,  'นัส',       t_delivery, 'ทีมจัดส่ง'),
    (7,  'เนตร',     t_delivery, 'ทีมจัดส่ง'),
    (8,  'มาร์ช',     t_admin,    'หัวหน้าทีม admin'),
    (9,  'เอฟ',      t_admin,    'แอดมิน'),
    (10, 'เท่',       t_face,     'หัวหน้าทีมจัดเตรียมหรีด (ทำงานทีมจัดส่งด้วย)'),
    (11, 'ฌิ',        t_face,     'ทีมจัดเตรียมหรีด'),
    (12, 'จอย',      t_face,     'ทีมจัดเตรียมหรีด'),
    (13, 'บอส',      t_face,     'ทีมจัดเตรียมหรีด'),
    (14, 'น้าเหมียว', t_flower,   'หัวหน้าทีมสร้างและซ่อมแซมหรีด'),
    (15, 'อ้อม',      t_flower,   'ทีมสร้างและซ่อมแซมหรีด'),
    (16, 'พล',       t_flower,   'ทีมสร้างและซ่อมแซมหรีด'),
    (17, 'พิงค์',     t_docs,     null)
  ) as x(n, nick, team, pos);

  -- เท่ทำงาน 2 ทีม
  insert into employee_teams
  select e.id, t_delivery from employees e where e.company_id = c and e.nickname = 'เท่';

  -- หัวหน้าทีม
  update teams set lead_employee_id = (select id from employees where company_id = c and nickname = 'บู') where id = t_delivery;
  update teams set lead_employee_id = (select id from employees where company_id = c and nickname = 'มาร์ช') where id = t_admin;
  update teams set lead_employee_id = (select id from employees where company_id = c and nickname = 'เท่') where id = t_face;
  update teams set lead_employee_id = (select id from employees where company_id = c and nickname = 'น้าเหมียว') where id = t_flower;

  -- ---------------- ประเภทลา ----------------
  insert into leave_types (company_id, code, name, color, is_paid, counts_toward_clash, requires_attachment_after_days) values
    (c, 'vacation', 'ลาพักร้อน', '#f6c90e', true, true,  null),
    (c, 'personal', 'ลากิจ',     '#2e9e5b', true, true,  null),
    (c, 'sick',     'ลาป่วย',    '#d64040', true, false, 3);

  -- สิทธิ์ลาขั้นต่ำตามกฎหมาย (พ.ร.บ.คุ้มครองแรงงาน ม.30, 34, 57)
  insert into company_settings (company_id, key, value, effective_from, note) values
    (c, 'leave.law.personal', '3',  '2026-01-01', 'ลากิจ ≥3 วันทำงาน/ปี (ม.34)'),
    (c, 'leave.law.vacation', '6',  '2026-01-01', 'พักร้อน ≥6 วันทำงาน/ปี เมื่อทำงานครบ 1 ปี (ม.30)'),
    (c, 'leave.law.sick',     '30', '2026-01-01', 'ลาป่วยได้ค่าจ้าง ≤30 วันทำงาน/ปี (ม.57)');

  -- ---------------- กฎเงินพิเศษ ----------------
  insert into allowance_rules (company_id, code, name, unit, amount, conditions, effective_from) values
    (c, 'morning_shift', 'เบี้ยเข้าเช้า', 'per_day', 150,
        '{"schedule_kind":"morning_shift","requires_checkin":true}', '2026-01-01'),
    (c, 'holiday_work', 'ทำงานวันหยุดนักขัตฤกษ์', 'wage_multiplier', 1.0,
        '{"schedule_kind":"holiday_work","monthly_extra":1.0,"daily_total":2.0}', '2026-01-01'),
    (c, 'weekly_off_work', 'ทำงานวันหยุดประจำสัปดาห์', 'wage_multiplier', 1.0,
        '{"monthly_extra":1.0,"daily_total":2.0}', '2026-01-01');

  -- ---------------- บทบาทและสิทธิ์ ----------------
  insert into roles (company_id, name) values (c, 'พนักงาน')     returning id into r_staff;
  insert into roles (company_id, name) values (c, 'หัวหน้าทีม')   returning id into r_lead;
  insert into roles (company_id, name) values (c, 'ผู้จัดการ')    returning id into r_mgr;
  insert into roles (company_id, name) values (c, 'ทีม HR')      returning id into r_hr;
  insert into roles (company_id, name) values (c, 'ทีมการเงิน')   returning id into r_fin;
  insert into roles (company_id, name, is_owner) values (c, 'เจ้าของ', true) returning id into r_owner;

  insert into role_permissions (role_id, permission, scope)
  select r_staff, p, 'self'::permission_scope from unnest(array[
    'leave.request','attendance.view','leave.view','schedule.view','trips.view','expense.view','payroll.view','employee.view'
  ]) p;

  insert into role_permissions (role_id, permission, scope)
  select r_lead, p, 'team'::permission_scope from unnest(array[
    'employee.view','attendance.view','attendance.approve','leave.view','leave.approve','schedule.view','schedule.manage',
    'expense.view','expense.approve','trips.view','trips.approve','review.view','review.manage',
    'notes.view','notes.write'
  ]) p;

  insert into role_permissions (role_id, permission, scope)
  select r_mgr, p, 'all'::permission_scope from unnest(array[
    'leave.request','attendance.view','attendance.approve','leave.view','leave.approve','schedule.view','schedule.manage',
    'expense.view','expense.approve','trips.view','trips.approve','review.view','review.manage',
    'notes.view','notes.write','employee.view','reports.export'
  ]) p;

  insert into role_permissions (role_id, permission, scope)
  select r_hr, p, 'all'::permission_scope from unnest(array[
    'attendance.view','attendance.approve','leave.view','leave.approve','schedule.view','schedule.manage',
    'employee.view','employee.manage','review.view','review.manage','notes.view','notes.write',
    'payroll.view','reports.export'
  ]) p;

  insert into role_permissions (role_id, permission, scope)
  select r_fin, p, 'all'::permission_scope from unnest(array[
    'attendance.view','leave.view','expense.view','expense.approve','trips.view','payroll.view',
    'payroll.run','reports.export'
  ]) p;

  -- ทุกคนได้บทบาทพนักงาน, หัวหน้าทีมได้บทบาทหัวหน้าทีม, เจมส์ได้บทบาทผู้จัดการ
  insert into employee_roles select id, r_staff from employees where company_id = c;
  insert into employee_roles select lead_employee_id, r_lead from teams where company_id = c and lead_employee_id is not null;
  insert into employee_roles select id, r_mgr from employees where company_id = c and nickname = 'เจมส์';
  -- บัญชีแรกที่สมัครและเลือกว่าเป็น "พีท" จะได้บทบาทเจ้าของอัตโนมัติ ส่วน "ปา" ให้ตั้งในหน้าผู้ใช้ & สิทธิ์

  -- ---------------- หมวดเอกสาร ----------------
  insert into document_categories (company_id, name, has_expiry, expiry_alert_days, employee_can_view_own)
    values (c, 'ใบสมัครงาน', false, null, false) returning id into cat;
  insert into document_category_access values (cat, r_hr, 'manage', 'all');

  insert into document_categories (company_id, name, has_expiry, expiry_alert_days, employee_can_view_own)
    values (c, 'เอกสารประจำตัว', true, 30, false) returning id into cat;
  insert into document_category_access values (cat, r_hr, 'manage', 'all');

  insert into document_categories (company_id, name, has_expiry, expiry_alert_days, employee_can_view_own)
    values (c, 'สัญญาจ้างและข้อตกลง', true, 60, true) returning id into cat;
  insert into document_category_access values (cat, r_hr, 'manage', 'all');

  insert into document_categories (company_id, name, has_expiry, expiry_alert_days, employee_can_view_own)
    values (c, 'เอกสารการเงิน', false, null, false) returning id into cat;
  insert into document_category_access values (cat, r_fin, 'manage', 'all');

  insert into document_categories (company_id, name, has_expiry, expiry_alert_days, employee_can_view_own)
    values (c, 'เอกสารสุขภาพ', false, null, false) returning id into cat;
  insert into document_category_access values (cat, r_hr, 'manage', 'all');

  insert into document_categories (company_id, name, has_expiry, expiry_alert_days, employee_can_view_own)
    values (c, 'หนังสือเตือนและเอกสารวินัย', false, null, true) returning id into cat;
  insert into document_category_access values (cat, r_hr, 'manage', 'all');

  insert into document_categories (company_id, name, has_expiry, expiry_alert_days, employee_can_view_own)
    values (c, 'เอกสารยานพาหนะ', true, 30, false) returning id into cat;
  insert into document_category_access values (cat, r_mgr, 'view', 'all');

  -- สถานที่: ใส่พิกัดร้านจริงในแอป (หน้าตั้งค่า > สถานที่) แล้วเพิ่มวัดที่ไปบ่อย
  -- insert into locations (company_id, name, location_type, lat, lng) values (c, 'ร้านหรีดบุญ', 'store', <lat>, <lng>);
end $$;

-- =====================================================================
-- โมดูล 11 (รันหลัง 0002_notifications_announcements.sql)
-- =====================================================================
do $$
declare c uuid;
begin
  select id into c from companies where name = 'ร้านหรีดบุญ';

  insert into role_permissions (role_id, permission, scope)
  select id, 'announcement.manage', 'all' from roles
  where company_id = c and name in ('ผู้จัดการ', 'ทีม HR');

  insert into notification_settings (company_id, kind, enabled, mandatory, params) values
    (c, 'approval.pending',      true, true,  '{}'),
    (c, 'approval.decided',      true, true,  '{}'),
    (c, 'schedule.changed',      true, true,  '{}'),
    (c, 'checkin.reminder',      true, false, '{"minutes_after_start":15}'),
    (c, 'standby.return',        true, true,  '{}'),
    (c, 'payslip.ready',         true, false, '{}'),
    (c, 'late.threshold',        true, false, '{}'),
    (c, 'trip.flagged',          true, false, '{}'),
    (c, 'document.expiring',     true, false, '{}'),
    (c, 'announcement.new',      true, true,  '{}'),
    (c, 'announcement.reminder', true, true,  '{}');
end $$;
