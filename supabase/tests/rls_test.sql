\set ON_ERROR_STOP 1

do $$
declare c uuid; c2 uuid; td uuid; tf uuid; e record;
begin
  select id into c from companies where name='ร้านหรีดบุญ';
  insert into companies(name) values ('ธุรกิจอื่น') returning id into c2;
  select id into td from teams where company_id=c and name='ทีมจัดส่ง';
  select id into tf from teams where company_id=c and name='ทีมจัดเตรียมหรีด';
  insert into employees(id,company_id,user_id,nickname,first_name,last_name,team_id,base_salary) values
   ('00000000-0000-0000-0000-0000000000a1',c,'10000000-0000-0000-0000-0000000000a1','โอ','เจ้าของ','ร้าน',null,50000),
   ('00000000-0000-0000-0000-0000000000a2',c,'10000000-0000-0000-0000-0000000000a2','มิ้น','ผู้จัดการ','ร้าน',null,30000),
   ('00000000-0000-0000-0000-0000000000a3',c,'10000000-0000-0000-0000-0000000000a3','ลี','หัวหน้า','ส่ง',td,20000),
   ('00000000-0000-0000-0000-0000000000a4',c,'10000000-0000-0000-0000-0000000000a4','ดี','คนส่ง','หนึ่ง',td,15000),
   ('00000000-0000-0000-0000-0000000000a5',c,'10000000-0000-0000-0000-0000000000a5','เอฟ','ช่าง','หน้าหรีด',tf,15000);
  insert into employees(id,company_id,user_id,nickname,first_name,last_name,pay_type,daily_wage) values
   ('00000000-0000-0000-0000-0000000000b1',c2,'10000000-0000-0000-0000-0000000000b1','เอ็กซ์','คน','อื่น','daily',400);
  insert into profiles (id, company_id, username, display_name, status)
    select user_id, company_id, 'u_' || nickname, nickname, 'active' from employees where user_id is not null;
  update teams set lead_employee_id='00000000-0000-0000-0000-0000000000a3' where id=td;
  insert into employee_roles select '00000000-0000-0000-0000-0000000000a1', id from roles where company_id=c and name='เจ้าของ';
  insert into employee_roles select '00000000-0000-0000-0000-0000000000a2', id from roles where company_id=c and name='ผู้จัดการ';
  insert into employee_roles select '00000000-0000-0000-0000-0000000000a3', id from roles where company_id=c and name in ('หัวหน้าทีม','พนักงาน');
  insert into employee_roles select '00000000-0000-0000-0000-0000000000a4', id from roles where company_id=c and name='พนักงาน';
  insert into employee_roles select '00000000-0000-0000-0000-0000000000a5', id from roles where company_id=c and name='พนักงาน';
  for e in select id, company_id from employees loop
    insert into attendance(company_id, employee_id, work_date) values (e.company_id, e.id, current_date);
  end loop;
  insert into employee_notes(company_id, employee_id, author_id, body) values
   (c,'00000000-0000-0000-0000-0000000000a4','00000000-0000-0000-0000-0000000000a2','ลาป่วยติดวันหยุด 3 ครั้ง');
  insert into payroll_runs(id,company_id,period_start,period_end,status) values
   ('20000000-0000-0000-0000-000000000001',c,'2026-11-01','2026-11-30','confirmed'),
   ('20000000-0000-0000-0000-000000000002',c,'2026-12-01','2026-12-31','draft');
  insert into payslips(company_id,payroll_run_id,employee_id,legal_name,net) values
   (c,'20000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000a4','คนส่ง หนึ่ง',15000),
   (c,'20000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-0000000000a4','คนส่ง หนึ่ง',15500);
end $$;

create function pg_temp.as_user(u text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', u, false); end $$;

\echo '--- who | attendance rows | employees rows | notes rows | payslips rows | settings rows'
set role authenticated;
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a4');
select 'driver D' who,(select count(*) from attendance) att,(select count(*) from employees) emp,(select count(*) from employee_notes) notes,(select count(*) from payslips) slips,(select count(*) from company_settings) settings,(select count(*) from employee_directory) dir;
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a3');
select 'lead L' who,(select count(*) from attendance) att,(select count(*) from employees) emp,(select count(*) from employee_notes) notes,(select count(*) from payslips) slips,(select count(*) from company_settings) settings,(select count(*) from employee_directory) dir;
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a2');
select 'manager M' who,(select count(*) from attendance) att,(select count(*) from employees) emp,(select count(*) from employee_notes) notes,(select count(*) from payslips) slips,(select count(*) from company_settings) settings,(select count(*) from employee_directory) dir;
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a1');
select 'owner O' who,(select count(*) from attendance) att,(select count(*) from employees) emp,(select count(*) from employee_notes) notes,(select count(*) from payslips) slips,(select count(*) from company_settings) settings,(select count(*) from employee_directory) dir;
select pg_temp.as_user('10000000-0000-0000-0000-0000000000b1');
select 'other co X' who,(select count(*) from attendance) att,(select count(*) from employees) emp,(select count(*) from employee_notes) notes,(select count(*) from payslips) slips,(select count(*) from company_settings) settings,(select count(*) from employee_directory) dir;

\echo '--- display_name'
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a1');
select display_name from employees where user_id is not null order by display_name limit 3;

\echo '--- driver tries to write a note about himself / edit settings (expect 0 rows / error)'
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a4');
update company_settings set value='0' where key='fuel.cost_per_km';
\set ON_ERROR_STOP 0
insert into employee_notes(company_id, employee_id, author_id, body)
  select company_id, id, id, 'x' from employees where id='00000000-0000-0000-0000-0000000000a4';
\echo '--- driver checks out today (expect UPDATE 1) and edits yesterday (expect UPDATE 0)'
update attendance set check_out_at=now() where employee_id='00000000-0000-0000-0000-0000000000a4' and work_date=current_date;
update attendance set late_minutes=0 where employee_id='00000000-0000-0000-0000-0000000000a4' and work_date=current_date-1;
reset role;
\echo '--- audit rows'
select table_name, action, count(*) from audit_log group by 1,2 order by 1,2;
