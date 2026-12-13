-- ทดสอบระบบลางาน (0003) บน PostgreSQL ธรรมดา
-- ลำดับ: local_auth_stub.sql → (default privileges ด้านล่าง) → 0001 → 0002 → 0003 → seed_haribun.sql → ไฟล์นี้
\set ON_ERROR_STOP 0
\pset footer off

create function pg_temp.as_user(u uuid) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', coalesce(u::text, ''), false); end $$;
create function pg_temp.emp(n text) returns uuid language sql security definer as $$ select id from employees where nickname = n $$;
create function pg_temp.team(n text) returns uuid language sql security definer as $$ select id from teams where name = n $$;
create function pg_temp.uid(n text) returns uuid language sql security definer as $$ select id from profiles where username = n $$;

\echo '=== 1. ก่อนมีผู้ใช้: setup_status เห็นรายชื่อพนักงานให้เลือก (expect has_users false, 17 คน)'
select setup_status()->>'has_users' as has_users, jsonb_array_length(setup_status()->'employees') as n;

\echo '=== 2. สมัครบัญชีแรก (พีท) → founder ทันที'
insert into auth.users (email, raw_user_meta_data)
values ('a1@users.local', jsonb_build_object('username', 'หรีดบุญ', 'display_name', 'Pete', 'employee_id', pg_temp.emp('พีท')));
select p.username, p.status, e.nickname, r.name as role
from profiles p join employees e on e.user_id = p.id
join employee_roles er on er.employee_id = e.id join roles r on r.id = er.role_id where r.is_owner;

\echo '=== 3. สมัครซ้ำชื่อเดิม (expect error) / ชื่อสั้นเกิน (expect error)'
insert into auth.users (email, raw_user_meta_data) values ('a2@users.local', '{"username":"หรีดบุญ"}');
insert into auth.users (email, raw_user_meta_data) values ('a2@users.local', '{"username":"ab"}');

\echo '=== 4. พนักงานสมัครเอง → รอเปิดสิทธิ์'
insert into auth.users (email, raw_user_meta_data) values
  ('w@users.local',  '{"username":"wan","display_name":"ว่าน"}'),
  ('b@users.local',  '{"username":"boo","display_name":"บู"}'),
  ('j@users.local',  '{"username":"joy","display_name":"จอย"}'),
  ('f@users.local',  '{"username":"eff","display_name":"เอฟ"}');
select username, status from profiles order by created_at;
\echo '--- login_email แปลงชื่อผู้ใช้เป็นอีเมลภายใน (expect w@users.local)'
select login_email('WAN');

\echo '=== 5. ผู้ใช้ที่รอเปิดสิทธิ์ยังทำอะไรไม่ได้ (expect employee_id null, error ตอนยื่นลา)'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('wan'));
select my_access()->>'employee_id' as employee_id, my_access()#>>'{profile,status}' as status;
select request_leave(pg_temp.emp('ว่าน'), 'vacation', '2026-12-14', '2026-12-15');
reset role;

\echo '=== 6. founder เปิดสิทธิ์และผูกพนักงาน'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('หรีดบุญ'));
select admin_save_user(jsonb_build_object('id', pg_temp.uid('wan'), 'status', 'active', 'employee_id', pg_temp.emp('ว่าน'),
  'role_ids', (select jsonb_agg(id) from roles where name = 'พนักงาน')));
select admin_save_user(jsonb_build_object('id', pg_temp.uid('boo'), 'status', 'active', 'employee_id', pg_temp.emp('บู'),
  'role_ids', (select jsonb_agg(id) from roles where name in ('พนักงาน', 'หัวหน้าทีม'))));
select admin_save_user(jsonb_build_object('id', pg_temp.uid('joy'), 'status', 'active', 'employee_id', pg_temp.emp('จอย'),
  'role_ids', (select jsonb_agg(id) from roles where name = 'พนักงาน')));
-- เอฟ: สิทธิ์รายคนแบบเลือกทีม อนุมัติได้เฉพาะทีมจัดส่ง
select admin_save_user(jsonb_build_object('id', pg_temp.uid('eff'), 'status', 'active', 'employee_id', pg_temp.emp('เอฟ'),
  'role_ids', (select jsonb_agg(id) from roles where name = 'พนักงาน'),
  'perms', jsonb_build_object('leave.approve', jsonb_build_object('scope', 'teams', 'team_ids', jsonb_build_array(pg_temp.team('ทีมจัดส่ง'))))));
\echo '--- ตั้งวันหยุด (อาทิตย์) และวันเข้างานของว่าน + เงินเดือน (founder)'
select save_employee(jsonb_build_object('id', pg_temp.emp('ว่าน'), 'nickname', 'ว่าน', 'first_name', 'สมชาย',
  'team_id', pg_temp.team('ทีมจัดส่ง'), 'start_date', '2025-01-01', 'days_off', jsonb_build_array(0),
  'pay', jsonb_build_object('salary', 15000, 'fuel_rate', 5))) is not null as saved;
select save_employee(jsonb_build_object('id', pg_temp.emp('จอย'), 'nickname', 'จอย',
  'team_id', pg_temp.team('ทีมจัดเตรียมหรีด'), 'start_date', '2026-06-01', 'days_off', jsonb_build_array(1))) is not null as saved;
reset role;

\echo '=== 7. ว่านยื่นพักร้อน จ.14–อา.20 ธ.ค. (expect 6 วัน ไม่นับวันอาทิตย์, pending)'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('wan'));
select r->>'request_no' as no, r->>'days' as days, r->>'status' as status
from (select request_leave(pg_temp.emp('ว่าน'), 'vacation', '2026-12-14', '2026-12-20', false, 'กลับบ้าน') r) x;
\echo '--- ยื่นซ้อนช่วงเดิม (expect error มีใบลาอยู่แล้ว)'
select request_leave(pg_temp.emp('ว่าน'), 'sick', '2026-12-16', '2026-12-16');
\echo '--- ลากิจ 4 วัน เกินโควต้า 3 → ถามยืนยันก่อน (expect need_confirm true)'
select r->>'need_confirm' as need_confirm, r->'warnings'->>0 as warning
from (select request_leave(pg_temp.emp('ว่าน'), 'personal', '2026-12-22', '2026-12-25') r) x;
\echo '--- ยืนยันส่งต่อ (expect pending 4 วัน)'
select r->>'days' as days, r->>'status' as status
from (select request_leave(pg_temp.emp('ว่าน'), 'personal', '2026-12-22', '2026-12-25', false, null, null, false, true) r) x;
\echo '--- ครึ่งวันข้ามหลายวัน ระบบนับเต็มวัน (expect 2 วัน)'
select r->>'days' as days from (select request_leave(pg_temp.emp('ว่าน'), 'sick', '2026-12-28', '2026-12-29', true) r) x;
\echo '--- ลาเฉพาะวันอาทิตย์ (expect error วันหยุดทั้งหมด)'
select request_leave(pg_temp.emp('ว่าน'), 'sick', '2026-12-27', '2026-12-27');
\echo '--- อนุมัติใบลาตัวเอง (expect error)'
select decide_leave((select id from leave_requests where request_no = 'L00001'), 'approved');
\echo '--- ว่านดูวันลาคงเหลือ (expect เห็นเฉพาะของตัวเอง 3 แถว)'
select code, quota, used, pending, remaining from leave_balances(2026) order by code;
\echo '--- ว่านอ่านเงินเดือนตัวเองโดยตรง (expect permission denied)'
select base_salary from employees where nickname = 'ว่าน';
reset role;

\echo '=== 8. บู (หัวหน้าทีมจัดส่ง) อนุมัติ'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('boo'));
select count(*) as leaves_seen from leave_requests;
select decide_leave((select id from leave_requests where request_no = 'L00001'), 'approved', 'โอเค');
select request_no, status, decision_note from leave_requests order by request_no;
\echo '--- บูเห็นเงินเดือน / payroll (expect permission denied, error)'
select base_salary from employees limit 1;
select payroll_rows(2026);
reset role;

\echo '=== 9. จอยยื่นลา บูอนุมัติไม่ได้ (ต่างทีม) เอฟก็ไม่ได้ (ได้เฉพาะทีมจัดส่ง)'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('joy'));
select r->>'request_no' as no, r->>'status' as status
from (select request_leave(pg_temp.emp('จอย'), 'personal', '2026-12-15', '2026-12-15') r) x;
\echo '--- จอยลาพักร้อน ยังทำงานไม่ครบปี (expect need_confirm, โควต้า 0)'
select r->'warnings'->>0 as warning from (select request_leave(pg_temp.emp('จอย'), 'vacation', '2026-12-17', '2026-12-17') r) x;
select pg_temp.as_user(pg_temp.uid('boo'));
select decide_leave((select id from leave_requests where request_no = 'L00004'), 'approved');
select pg_temp.as_user(pg_temp.uid('eff'));
select decide_leave((select id from leave_requests where request_no = 'L00004'), 'approved');
\echo '--- เอฟอนุมัติใบลาว่าน (ทีมจัดส่ง) ได้ (expect สำเร็จ)'
select decide_leave((select id from leave_requests where request_no = 'L00002'), 'approved');
select request_no, status from leave_requests order by request_no;
reset role;

\echo '=== 10. ยกเลิก'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('wan'));
\echo '--- ว่านยกเลิกใบที่อนุมัติแล้ว (expect error)'
select cancel_leave((select id from leave_requests where request_no = 'L00001'));
\echo '--- ว่านยกเลิกใบที่รออนุมัติ (expect สำเร็จ)'
select cancel_leave((select id from leave_requests where request_no = 'L00003'));
select pg_temp.as_user(pg_temp.uid('boo'));
\echo '--- บูยกเลิกใบที่อนุมัติแล้ว (expect สำเร็จ)'
select cancel_leave((select id from leave_requests where request_no = 'L00002'));
select request_no, status, decision_note from leave_requests where employee_id = pg_temp.emp('ว่าน') order by request_no;
reset role;

\echo '=== 11. founder เห็นเงินเดือนผ่าน payroll_rows (expect 15000, ค่าน้ำมัน 5)'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('หรีดบุญ'));
select x->>'nickname' as nick, x->>'salary' as salary, x->>'fuel_rate' as fuel, x#>>'{leave,vacation,used}' as vac_used
from jsonb_array_elements(payroll_rows(2026)) x where x->>'nickname' = 'ว่าน';
\echo '--- founder ลดสิทธิ์ตัวเอง (expect error)'
select admin_save_user(jsonb_build_object('id', pg_temp.uid('หรีดบุญ'), 'status', 'active', 'employee_id', pg_temp.emp('พีท'), 'role_ids', '[]'::jsonb));
\echo '--- บูพยายามตั้งตัวเองเป็น founder (expect error ไม่มีสิทธิ์)'
select pg_temp.as_user(pg_temp.uid('boo'));
select admin_save_user(jsonb_build_object('id', pg_temp.uid('boo'), 'status', 'active', 'employee_id', pg_temp.emp('บู'),
  'role_ids', (select jsonb_agg(id) from roles where is_owner)));
\echo '--- my_access ของบู (expect leave.approve = team)'
select my_access()->'perms'->>'leave.approve' as approve, my_access()->>'is_owner' as owner;
reset role;

\echo '=== 12. ปิดบัญชีว่าน → ทำอะไรไม่ได้ทันที (expect leaves_seen 0)'
set role authenticated;
select pg_temp.as_user(pg_temp.uid('หรีดบุญ'));
select admin_save_user(jsonb_build_object('id', pg_temp.uid('wan'), 'status', 'disabled', 'employee_id', pg_temp.emp('ว่าน'),
  'role_ids', (select jsonb_agg(id) from roles where name = 'พนักงาน')));
select pg_temp.as_user(pg_temp.uid('wan'));
select count(*) as leaves_seen from leave_requests;
reset role;
