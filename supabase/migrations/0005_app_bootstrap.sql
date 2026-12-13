-- =====================================================================
-- 0005: ข้อมูลตั้งต้นของแอปหลังล็อกอิน (เรียกครั้งเดียว)
-- คืนค่าสิทธิ์ ทีม ประเภทลา รายชื่อ และรายชื่อพนักงานที่ฉันอนุมัติ/ดู/แก้ไขได้
-- (ฝั่งเซิร์ฟเวอร์ยังตรวจสิทธิ์ซ้ำทุกคำสั่ง ข้อมูลนี้ใช้ซ่อน/แสดงปุ่มเท่านั้น)
-- =====================================================================

create or replace function app_bootstrap(p_year int) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  co uuid := current_company_id();
  me uuid := current_employee_id();
begin
  if me is null then
    return jsonb_build_object('access', my_access());
  end if;
  return jsonb_build_object(
    'access', my_access(),
    'today', to_char(now() at time zone 'Asia/Bangkok', 'YYYY-MM-DD'),
    'company', (select jsonb_build_object('id', id, 'name', name) from companies where id = co),
    'law', jsonb_build_object(
      'personal', setting_num(co, 'leave.law.personal', 3),
      'vacation', setting_num(co, 'leave.law.vacation', 6),
      'sick',     setting_num(co, 'leave.law.sick', 30)),
    'teams', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'lead_employee_id', lead_employee_id)
                                        order by created_at, name)
                       from teams where company_id = co), '[]'),
    'leave_types', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'code', code, 'name', name, 'color', color)
                                              order by case code when 'vacation' then 1 when 'personal' then 2 when 'sick' then 3 else 9 end)
                             from leave_types where company_id = co and code is not null), '[]'),
    'directory', coalesce((select jsonb_agg(jsonb_build_object(
                             'id', e.id, 'nickname', e.nickname, 'display_name', e.display_name,
                             'team_id', e.team_id, 'extra_team_ids', to_jsonb(array(select team_id from employee_teams where employee_id = e.id)),
                             'position_title', e.position_title, 'days_off', to_jsonb(e.days_off),
                             'active', e.status = 'active', 'photo_path', e.photo_path,
                             'employee_code', e.employee_code,
                             'has_start_date', e.start_date is not null)
                           order by e.employee_code nulls last, e.nickname)
                           from employees e where e.company_id = co), '[]'),
    'can_approve', coalesce((select jsonb_agg(e.id) from employees e where e.company_id = co and can_approve(e.id)), '[]'),
    'can_view_leave', coalesce((select jsonb_agg(e.id) from employees e where e.company_id = co
                                 and (e.id = me or has_permission('leave.view', e.id) or has_permission('leave.approve', e.id))), '[]'),
    'can_view_employee', coalesce((select jsonb_agg(e.id) from employees e where e.company_id = co
                                    and (e.id = me or has_permission('employee.view', e.id))), '[]'),
    'can_manage_employee', coalesce((select jsonb_agg(e.id) from employees e where e.company_id = co
                                      and has_permission('employee.manage', e.id)), '[]'),
    'can_add_employee', is_owner() or has_company_permission('employee.manage') or exists (
        select 1 from employee_permissions where employee_id = me and permission = 'employee.manage'),
    'balances', coalesce((select jsonb_agg(to_jsonb(b)) from leave_balances(p_year) b), '[]')
  );
end $$;

-- รายละเอียดพนักงานที่ฉันดูได้ (ไม่มีข้อมูลเงิน)
create or replace function employee_detail(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if not (p_id = current_employee_id() or has_permission('employee.view', p_id)) then
    raise exception 'คุณไม่มีสิทธิ์ดูข้อมูลพนักงานคนนี้';
  end if;
  select jsonb_build_object(
    'id', e.id, 'employee_code', e.employee_code, 'nickname', e.nickname, 'first_name', e.first_name,
    'last_name', e.last_name, 'team_id', e.team_id,
    'extra_team_ids', to_jsonb(array(select team_id from employee_teams where employee_id = e.id)),
    'position_title', e.position_title, 'start_date', e.start_date, 'days_off', to_jsonb(e.days_off),
    'personal_quota', e.personal_quota, 'vacation_quota', e.vacation_quota, 'sick_quota', e.sick_quota,
    'phone', e.phone, 'notes', e.notes, 'photo_path', e.photo_path, 'active', e.status = 'active',
    'can_edit', has_permission('employee.manage', e.id),
    'pay', case when is_owner() then jsonb_build_object(
      'salary', e.base_salary, 'other_income', e.other_income, 'other_income_note', e.other_income_note,
      'benefits', e.benefits,
      'fuel_rate', (select rate_per_km from fuel_rates f where f.employee_id = e.id order by effective_from desc limit 1)) end,
    'documents', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'title', d.title, 'category', c.name,
                                                               'path', d.storage_path, 'created_at', d.created_at)
                                            order by d.created_at desc)
                           from employee_documents d join document_categories c on c.id = d.category_id
                           where d.employee_id = e.id and d.deleted_at is null
                             and document_access(d.category_id, e.id) in ('view', 'manage')), '[]')
  ) into r from employees e where e.id = p_id;
  return r;
end $$;
