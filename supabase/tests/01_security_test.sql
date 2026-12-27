\set ON_ERROR_STOP on
\set QUIET on
\pset tuples_only on
\pset format unaligned
create schema t;
create table t.results (n serial, name text, ok boolean);
grant usage on schema t to authenticated; grant all on all tables in schema t to authenticated; grant all on all sequences in schema t to authenticated;
create function t.check(name text, ok boolean) returns void language sql as $$ insert into t.results(name,ok) values (name, coalesce(ok,false)) $$;
create function t.fails(name text, q text) returns void language plpgsql as $$
begin
  begin execute q; exception when others then insert into t.results(name,ok) values (name,true); return; end;
  insert into t.results(name,ok) values (name,false);
end $$;
create function t.id(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-' || lpad(n::text,12,'0'))::uuid $$;
create function t.login(u int, aal text default 'aal1') returns void language sql as
$$ select set_config('request.jwt.claims', json_build_object('sub', t.id(u), 'aal', aal)::text, false) $$;

-- synthetische testdata: org 1 (Joshmer-test) en org 2
insert into auth.users select t.id(g) from generate_series(1,6) g;
insert into organizations(id,name) values (t.id(1001),'Test A'),(t.id(1002),'Test B');
-- 1=directeur 2=HR 3=supervisor 4=medewerker 5=medewerker zonder supervisorband 6=directeur org B
insert into organization_members(id,organization_id,user_id)
 select t.id(100+g), case when g=6 then t.id(1002) else t.id(1001) end, t.id(g) from generate_series(1,6) g;
insert into user_role_assignments(organization_id,member_id,role_code) values
 (t.id(1001),t.id(101),'super_admin'),(t.id(1001),t.id(102),'hr_manager'),(t.id(1001),t.id(103),'supervisor'),
 (t.id(1001),t.id(104),'employee'),(t.id(1001),t.id(105),'employee'),(t.id(1002),t.id(106),'super_admin');
insert into employees(id,organization_id,member_id,employee_number,first_name,last_name,supervisor_id) values
 (t.id(203),t.id(1001),t.id(103),'E3','Sup','Test',null),
 (t.id(202),t.id(1001),t.id(102),'E2','Hr','Test',null),
 (t.id(204),t.id(1001),t.id(104),'E4','Med','Een',t.id(203)),
 (t.id(205),t.id(1001),t.id(105),'E5','Med','Twee',null),
 (t.id(206),t.id(1002),t.id(106),'B1','Ander','Bedrijf',null);
insert into employee_bank_accounts(organization_id,employee_id,bank_name,account_number,account_holder,currency)
 values (t.id(1001),t.id(204),'Testbank','TEST-ONLY','Med Een','SRD');
insert into work_locations(id,organization_id,name) values (t.id(301),t.id(1001),'Kantoor'),(t.id(302),t.id(1002),'B-locatie');
insert into location_geofences(location_id,organization_id,latitude,longitude) values (t.id(301),t.id(1001),5.8520,-55.2038);

set role authenticated;
-- tenant-isolatie
select t.login(6,'aal2');
select t.check('org B ziet geen medewerkers van org A', (select count(*)=1 from employees));
select t.check('org B ziet geen auditlog van org A', not exists(select 1 from audit_logs where organization_id=t.id(1001)));
select t.fails('org B kan geen medewerker in org A aanmaken', $q$insert into employees(organization_id,employee_number,first_name,last_name) values (t.id(1001),'X','x','x')$q$);
select t.fails('org B kan niet inklokken bij org A', $q$select clock_event(t.id(1001),'clock_in',t.id(900),now(),t.id(301))$q$);
select t.fails('verwijzing naar locatie van ander bedrijf geweigerd', $q$insert into device_registrations(organization_id,kind,location_id,label) values (t.id(1002),'kiosk',t.id(301),'x')$q$);
-- MFA
select t.login(2,'aal1');
select t.check('HR zonder 2FA ziet geen bankgegevens', (select count(*)=0 from employee_bank_accounts));
select t.login(2,'aal2');
select t.check('HR met 2FA ziet bankgegevens', (select count(*)=1 from employee_bank_accounts));
select t.fails('HR kan zichzelf niet tot super_admin maken', $q$insert into user_role_assignments(organization_id,member_id,role_code) values (t.id(1001),t.id(102),'super_admin')$q$);
-- rollen
select t.login(3);
select t.check('supervisor ziet alleen zichzelf en team', (select count(*)=2 from employees));
select t.check('supervisor ziet geen bankgegevens', (select count(*)=0 from employee_bank_accounts));
select t.login(5);
select t.check('medewerker ziet alleen zichzelf', (select count(*)=1 from employees));
select t.check('medewerker ziet geen bankgegevens van collega', (select count(*)=0 from employee_bank_accounts));
select t.fails('medewerker kan geen registratie rechtstreeks invoegen', $q$insert into attendance_records(organization_id,employee_id,work_date,clock_in_event_id,clock_in_at) values (t.id(1001),t.id(205),current_date,t.id(1),now())$q$);
-- inklokken
select t.login(4);
select t.check('inklokken binnen geofence zonder GPS-vlag', not (clock_event(t.id(1001),'clock_in',t.id(901),now(),t.id(301),5.8520,-55.2038,10)->'flags') ?| array['outside_geofence','low_accuracy','no_gps']);
select t.check('zelfde idempotency key wordt niet dubbel verwerkt', (clock_event(t.id(1001),'clock_in',t.id(901),now(),t.id(301))->>'replayed')::boolean);
select t.check('tweede inklok wordt gemarkeerd', (clock_event(t.id(1001),'clock_in',t.id(902),now(),t.id(301),5.8520,-55.2038,10)->'flags') ? 'already_clocked_in');
select t.check('er is een open registratie', (select count(*)=1 from attendance_records));
reset role;  -- tijd verschuiven, zodat uitklokken later is dan inklokken
update attendance_records set clock_in_at = now() - interval '8 hours';
set role authenticated; select t.login(4);
select t.check('uitklokken buiten geofence wordt gemarkeerd, niet geweigerd', (clock_event(t.id(1001),'clock_out',t.id(903),now(),t.id(301),5.9000,-55.2038,10)->'flags') ? 'outside_geofence');
select t.check('registratie staat op needs_review', (select status='needs_review' from attendance_records));
select t.fails('ruwe gebeurtenis is niet wijzigbaar', $q$update attendance_events set effective_time = now()$q$);
select t.fails('medewerker kan eigen uren niet goedkeuren', $q$select review_attendance((select id from attendance_records), true)$q$);
select t.login(3);
select t.check('supervisor keurt teamlid goed', (select review_attendance(id,true,'gecontroleerd') is not null from attendance_records));
select t.check('status is approved', (select status='approved' from attendance_records));
-- verlof
select t.login(2,'aal2');
insert into leave_types(id,organization_id,name_nl,name_en) values (t.id(401),t.id(1001),'Vakantie','Vacation');
select t.login(4);
insert into leave_requests(id,organization_id,employee_id,leave_type_id,starts_on,ends_on) values (t.id(501),t.id(1001),t.id(204),t.id(401),'2027-02-01','2027-02-05');
select t.fails('medewerker kan eigen verlof niet goedkeuren', $q$select decide_leave(t.id(501), true)$q$);
select t.fails('overlappend verlof geweigerd', $q$insert into leave_requests(organization_id,employee_id,leave_type_id,starts_on,ends_on) values (t.id(1001),t.id(204),t.id(401),'2027-02-03','2027-02-08')$q$);
select t.login(3);
select t.check('supervisor keurt verlof goed', (select decide_leave(t.id(501), true) is not null));
reset role;
-- loon op slot
insert into payroll_periods(id,organization_id,starts_on,ends_on) values (t.id(601),t.id(1001),'2027-01-01','2027-01-31');
insert into payroll_runs(id,organization_id,period_id,status) values (t.id(602),t.id(1001),t.id(601),'finalized');
select t.fails('afgesloten loonrun is niet wijzigbaar', $q$update payroll_runs set status='draft'$q$);
select t.fails('geen regels toevoegen aan afgesloten run', $q$insert into payroll_items(organization_id,run_id,employee_id,kind,description,amount,currency) values (t.id(1001),t.id(602),t.id(204),'base','x',1,'SRD')$q$);
select t.check('rekeningnummer staat niet in auditlog', not exists(select 1 from audit_logs where new_data ? 'account_number'));
select t.check('RLS staat aan op elke tabel', not exists(select 1 from pg_tables where schemaname='public' and not rowsecurity));

select case when ok then 'OK   ' else 'FOUT ' end || name from t.results order by n;
select count(*) filter (where ok) || ' van ' || count(*) || ' tests geslaagd; ' || (select count(*) from pg_tables where schemaname='public') || ' tabellen' from t.results;
