-- =====================================================================
-- โมดูล 11: แจ้งเตือน (push) และประกาศที่ต้องกดรับทราบ
-- รันต่อจาก 0001_init.sql
-- สิทธิ์ใหม่: announcement.manage (ขอบเขต all)
-- =====================================================================

create type announcement_target_type as enum ('all', 'team', 'position', 'employee');

-- ---------------------------------------------------------------------
-- ประกาศ (แก้ไข = สร้างเวอร์ชันใหม่เป็นแถวใหม่ ต้องรับทราบใหม่)
-- ---------------------------------------------------------------------
create table announcements (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null references companies(id) on delete cascade,
  title           text not null,
  body            text not null,
  attachment_path text,                 -- PDF ใน storage
  requires_ack    boolean not null default true,
  is_blocking     boolean not null default false,  -- ขึ้นทับหน้าแรกจนกว่าจะกดรับทราบ
  ack_due_date    date,
  remind_every_days int,                -- แจ้งเตือนซ้ำคนที่ยังไม่กด
  version         int not null default 1,
  replaces_id     uuid references announcements(id),
  published_at    timestamptz,          -- null = ร่าง ยังไม่ส่ง
  archived_at     timestamptz,
  created_by      uuid references employees(id),
  created_at      timestamptz not null default now()
);
create index on announcements (company_id, published_at desc);

create table announcement_targets (
  announcement_id uuid not null references announcements(id) on delete cascade,
  target_type     announcement_target_type not null,
  target_id       uuid,                 -- team / position / employee id; null เมื่อ all
  check ((target_type = 'all') = (target_id is null))
);
-- ใช้ unique index แทน primary key เพราะ target_id เป็น null ได้ (กรณี all)
create unique index announcement_targets_uniq
  on announcement_targets (announcement_id, target_type, coalesce(target_id, '00000000-0000-0000-0000-000000000000'));

-- เปิดอ่านแล้ว (ต้องมีก่อนจึงกดรับทราบได้)
create table announcement_views (
  announcement_id uuid not null references announcements(id) on delete cascade,
  employee_id     uuid not null references employees(id) on delete cascade,
  first_viewed_at timestamptz not null default now(),
  primary key (announcement_id, employee_id)
);

-- รับทราบแล้ว: เพิ่มได้อย่างเดียว แก้หรือลบไม่ได้
create table announcement_acknowledgements (
  id              uuid primary key default gen_random_uuid(),
  company_id      uuid not null references companies(id) on delete cascade,
  announcement_id uuid not null references announcements(id) on delete cascade,
  employee_id     uuid not null references employees(id) on delete cascade,
  acknowledged_at timestamptz not null default now(),
  device_info     jsonb,                -- รุ่นเครื่อง ระบบปฏิบัติการ เวอร์ชันแอป
  unique (announcement_id, employee_id)
);

-- ---------------------------------------------------------------------
-- แจ้งเตือน
-- ---------------------------------------------------------------------
-- ชนิดเหตุการณ์และการเปิด-ปิดระดับบริษัท
-- kind ตัวอย่าง: approval.pending, approval.decided, schedule.changed,
--   checkin.reminder, standby.return, payslip.ready, late.threshold,
--   trip.flagged, document.expiring, announcement.new, announcement.reminder
create table notification_settings (
  company_id  uuid not null references companies(id) on delete cascade,
  kind        text not null,
  enabled     boolean not null default true,
  mandatory   boolean not null default false,   -- พนักงานปิดเสียงไม่ได้
  params      jsonb not null default '{}'::jsonb,  -- เช่น {"minutes_after_start":15}
  primary key (company_id, kind)
);

-- พนักงานปิดเสียงเรื่องที่ไม่บังคับ
create table notification_mutes (
  employee_id uuid not null references employees(id) on delete cascade,
  kind        text not null,
  primary key (employee_id, kind)
);

-- กล่องแจ้งเตือนในแอป (ระบบหลังบ้านเป็นผู้สร้าง)
create table notifications (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references companies(id) on delete cascade,
  employee_id uuid not null references employees(id) on delete cascade,
  kind        text not null,
  title       text not null,
  body        text,
  link        text,                     -- หน้าที่จะเปิดเมื่อกด เช่น /leave/<id>
  pushed_at   timestamptz,              -- ส่ง push สำเร็จเมื่อไหร่
  read_at     timestamptz,
  created_at  timestamptz not null default now()
);
create index on notifications (employee_id, created_at desc);

-- เครื่องที่รับ push (มือถือ หรือเบราว์เซอร์บนคอม)
create table device_tokens (
  id          uuid primary key default gen_random_uuid(),
  employee_id uuid not null references employees(id) on delete cascade,
  token       text not null unique,     -- FCM token
  platform    text not null check (platform in ('ios', 'android', 'web')),
  last_seen_at timestamptz not null default now()
);

-- =====================================================================
-- ฟังก์ชัน
-- =====================================================================

-- ประกาศนี้ส่งถึงพนักงาน emp หรือไม่
create or replace function is_announcement_target(ann uuid, emp uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from announcement_targets t
    join announcements a on a.id = t.announcement_id
    join employees e on e.id = emp and e.company_id = a.company_id
    where t.announcement_id = ann
      and (t.target_type = 'all'
           or (t.target_type = 'team'     and t.target_id = e.team_id)
           or (t.target_type = 'position' and t.target_id = e.position_id)
           or (t.target_type = 'employee' and t.target_id = e.id))
  )
$$;

-- สถานะรับทราบของทุกคนที่เป็นเป้าหมาย (ใช้ทำหน้าสรุปและ Excel)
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

-- =====================================================================
-- Row Level Security
-- =====================================================================
alter table announcements enable row level security;
create policy announcements_read on announcements for select
  using (company_id = current_company_id()
         and (has_company_permission('announcement.manage')
              or (published_at is not null and is_announcement_target(id, current_employee_id()))));
create policy announcements_manage on announcements for all
  using (company_id = current_company_id() and has_company_permission('announcement.manage'))
  with check (company_id = current_company_id() and has_company_permission('announcement.manage'));

-- ห้ามแก้เนื้อหาประกาศที่ส่งแล้ว (ให้สร้างเวอร์ชันใหม่) แก้ได้แค่ archived_at
create or replace function announcements_freeze() returns trigger
language plpgsql as $$
begin
  if old.published_at is not null and (
       new.title is distinct from old.title or new.body is distinct from old.body
       or new.attachment_path is distinct from old.attachment_path
       or new.version is distinct from old.version
       or new.published_at is distinct from old.published_at) then
    raise exception 'ประกาศที่ส่งแล้วแก้ไม่ได้ ให้สร้างเวอร์ชันใหม่';
  end if;
  return new;
end $$;
create trigger announcements_freeze before update on announcements
  for each row execute function announcements_freeze();

alter table announcement_targets enable row level security;
create policy ann_targets_read on announcement_targets for select
  using (exists (select 1 from announcements a where a.id = announcement_id));  -- ผ่าน RLS ของ announcements
create policy ann_targets_manage on announcement_targets for all
  using (has_company_permission('announcement.manage')
         and exists (select 1 from announcements a where a.id = announcement_id
                     and a.company_id = current_company_id() and a.published_at is null))
  with check (has_company_permission('announcement.manage')
         and exists (select 1 from announcements a where a.id = announcement_id
                     and a.company_id = current_company_id() and a.published_at is null));

alter table announcement_views enable row level security;
create policy ann_views_self_insert on announcement_views for insert
  with check (employee_id = current_employee_id()
              and is_announcement_target(announcement_id, employee_id));
create policy ann_views_read on announcement_views for select
  using (employee_id = current_employee_id() or has_company_permission('announcement.manage'));

alter table announcement_acknowledgements enable row level security;
-- กดรับทราบได้เฉพาะของตัวเอง ต้องเป็นเป้าหมาย ประกาศส่งแล้ว และเปิดอ่านแล้ว
create policy ann_ack_self_insert on announcement_acknowledgements for insert
  with check (
    company_id = current_company_id()
    and employee_id = current_employee_id()
    and is_announcement_target(announcement_id, employee_id)
    and exists (select 1 from announcements a where a.id = announcement_id and a.published_at is not null)
    and exists (select 1 from announcement_views v
                where v.announcement_id = announcement_acknowledgements.announcement_id
                  and v.employee_id = current_employee_id())
  );
create policy ann_ack_read on announcement_acknowledgements for select
  using (employee_id = current_employee_id()
         or (company_id = current_company_id() and has_company_permission('announcement.manage')));
-- ไม่มี policy update/delete = แก้หรือลบผ่านแอปไม่ได้

alter table notification_settings enable row level security;
create policy notif_settings_read on notification_settings for select
  using (company_id = current_company_id());
create policy notif_settings_manage on notification_settings for all
  using (company_id = current_company_id() and has_company_permission('settings.manage'))
  with check (company_id = current_company_id() and has_company_permission('settings.manage'));

alter table notification_mutes enable row level security;
create policy notif_mutes_self on notification_mutes for all
  using (employee_id = current_employee_id())
  with check (employee_id = current_employee_id());

alter table notifications enable row level security;
create policy notifications_self_read on notifications for select
  using (employee_id = current_employee_id());
create policy notifications_self_mark_read on notifications for update
  using (employee_id = current_employee_id())
  with check (employee_id = current_employee_id());
-- การสร้างแจ้งเตือนทำจากระบบหลังบ้าน (service role) เท่านั้น

alter table device_tokens enable row level security;
create policy device_tokens_self on device_tokens for all
  using (employee_id = current_employee_id())
  with check (employee_id = current_employee_id());

-- เก็บประวัติการแก้ไข
create trigger announcements_audit after insert or update or delete on announcements
  for each row execute function audit_trigger();
create trigger announcement_acknowledgements_audit after insert or update or delete on announcement_acknowledgements
  for each row execute function audit_trigger();
