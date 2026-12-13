\set ON_ERROR_STOP 1
-- ประกาศ PDPA ถึงทุกคน + ประกาศเฉพาะทีมจัดเตรียมหรีด
insert into announcements(id, company_id, title, body, requires_ack, is_blocking, published_at)
select '30000000-0000-0000-0000-000000000001', id, 'นโยบาย PDPA ฉบับใหม่', '...', true, true, now() from companies where name='ร้านหรีดบุญ';
insert into announcement_targets values ('30000000-0000-0000-0000-000000000001','all',null);
insert into announcements(id, company_id, title, body, published_at)
select '30000000-0000-0000-0000-000000000002', id, 'เฉพาะทีมจัดเตรียมหรีด', '...', now() from companies where name='ร้านหรีดบุญ';
insert into announcement_targets select '30000000-0000-0000-0000-000000000002','team', id from teams where name='ทีมจัดเตรียมหรีด';

create function pg_temp.as_user(u text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claim.sub', u, false); end $$;
set role authenticated;

\echo '--- driver sees which announcements (expect 1: PDPA only)'
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a4');
select title from announcements;
\echo '--- driver acks before opening (expect RLS error)'
\set ON_ERROR_STOP 0
insert into announcement_acknowledgements(company_id, announcement_id, employee_id)
select company_id, '30000000-0000-0000-0000-000000000001', id from employees where id='00000000-0000-0000-0000-0000000000a4';
\echo '--- driver opens then acks (expect INSERT 0 1 twice)'
insert into announcement_views(announcement_id, employee_id) values ('30000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-0000000000a4');
insert into announcement_acknowledgements(company_id, announcement_id, employee_id)
select company_id, '30000000-0000-0000-0000-000000000001', id from employees where id='00000000-0000-0000-0000-0000000000a4';
\echo '--- driver tries to un-ack (expect DELETE 0)'
delete from announcement_acknowledgements;
\echo '--- driver acks the face-team announcement he is not targeted by (expect RLS error)'
insert into announcement_views(announcement_id, employee_id) values ('30000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-0000000000a4');
\echo '--- face-team staff sees (expect 2)'
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a5');
select count(*) from announcements;
\echo '--- manager status report for PDPA (expect ทุกคนในร้าน, driver acked)'
select pg_temp.as_user('10000000-0000-0000-0000-0000000000a2');
select display_name, acknowledged_at is not null as acked from announcement_ack_status
 where announcement_id='30000000-0000-0000-0000-000000000001' order by 1;
\echo '--- manager edits a published announcement (expect error)'
update announcements set body='changed' where id='30000000-0000-0000-0000-000000000001';
\echo '--- other company sees (expect 0)'
select pg_temp.as_user('10000000-0000-0000-0000-0000000000b1');
select count(*) from announcements;
