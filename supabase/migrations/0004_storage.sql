-- =====================================================================
-- 0004: ที่เก็บไฟล์ (รูปพนักงาน, เอกสาร/สัญญา, ไฟล์แนบใบลา) บน Supabase Storage
-- ใช้ได้บน Supabase เท่านั้น (ต้องมี schema storage)
--
-- โครงสร้าง path:  <employee_id>/<หมวด>/<ชื่อไฟล์>
--   หมวด: photo | docs | leave
-- =====================================================================

insert into storage.buckets (id, name, public)
values ('hr-files', 'hr-files', false)
on conflict (id) do nothing;

create or replace function storage_employee(p_name text) returns uuid
language sql immutable as $$
  select case when split_part(p_name, '/', 1) ~ '^[0-9a-f-]{36}$'
              then split_part(p_name, '/', 1)::uuid end
$$;

-- เปิดดู: เจ้าตัว, คนที่ดูข้อมูลพนักงานได้, ผู้อนุมัติใบลา (สำหรับไฟล์แนบใบลา)
create policy hr_files_read on storage.objects for select to authenticated
  using (bucket_id = 'hr-files' and (
    storage_employee(name) = current_employee_id()
    or has_permission('employee.view', storage_employee(name))
    or (split_part(name, '/', 2) = 'leave' and has_permission('leave.approve', storage_employee(name)))
  ));

-- อัปโหลด: เจ้าตัวแนบไฟล์ใบลาของตัวเอง, ผู้อนุมัติแนบแทนได้, คนแก้ข้อมูลพนักงานได้ทุกหมวด
create policy hr_files_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'hr-files' and (
    (split_part(name, '/', 2) = 'leave' and (storage_employee(name) = current_employee_id()
                                             or can_approve(storage_employee(name))))
    or has_permission('employee.manage', storage_employee(name))
  ));

create policy hr_files_delete on storage.objects for delete to authenticated
  using (bucket_id = 'hr-files' and has_permission('employee.manage', storage_employee(name)));

-- เปลี่ยนรูป/เอกสารให้แอปรู้ path ของไฟล์
create or replace function set_employee_photo(p_emp uuid, p_path text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_permission('employee.manage', p_emp) then raise exception 'คุณไม่มีสิทธิ์'; end if;
  update employees set photo_path = p_path, updated_at = now() where id = p_emp;
end $$;
