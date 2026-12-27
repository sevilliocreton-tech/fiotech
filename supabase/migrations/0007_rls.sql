-- FioTech 0007: Row Level Security. Standaard is alles dicht.
do $$ declare t text;
begin
  for t in select tablename from pg_tables where schemaname='public' loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;
revoke all on all tables in schema public from anon, authenticated;
revoke all on all functions in schema public from public, anon;
revoke all on all functions in schema app from public, anon;
grant usage on schema app to authenticated;
grant execute on all functions in schema app to authenticated;
grant execute on function public.clock_event, public.review_attendance, public.decide_leave to authenticated;
grant select on all tables in schema public to authenticated;

-- Schrijfrechten per tabel. Niet genoemd = alleen via serverfuncties.
grant insert, update on public.organization_members, public.departments, public.job_positions, public.employees,
  public.employee_private_details, public.employment_contracts, public.employee_allowances,
  public.employee_bank_accounts, public.employee_documents, public.clients, public.work_locations,
  public.location_geofences, public.schedules, public.shifts, public.device_registrations,
  public.leave_types, public.sick_leave_records, public.payroll_rules, public.payroll_periods,
  public.announcements, public.app_settings to authenticated;
grant insert, delete on public.user_role_assignments to authenticated;
grant insert on public.leave_requests to authenticated;
grant update (name, timezone, default_currency, default_locale) on public.organizations to authenticated;
grant insert, update (display_name, locale) on public.user_profiles to authenticated;
grant update (read_at) on public.notifications to authenticated;

create policy read on public.roles for select to authenticated using (true);
create policy read on public.permissions for select to authenticated using (true);
create policy read on public.role_permissions for select to authenticated using (true);

create policy read on public.organizations for select to authenticated using (app.is_member(id));
create policy upd on public.organizations for update to authenticated
  using (app.has_permission(id,'org.manage')) with check (app.has_permission(id,'org.manage'));

create policy own on public.user_profiles for all to authenticated using (id = auth.uid()) with check (id = auth.uid());

create policy read on public.organization_members for select to authenticated
  using (user_id = auth.uid() or app.has_permission(organization_id,'users.manage'));
create policy ins on public.organization_members for insert to authenticated
  with check (app.has_permission(organization_id,'users.manage'));
create policy upd on public.organization_members for update to authenticated
  using (app.has_permission(organization_id,'users.manage')) with check (app.has_permission(organization_id,'users.manage'));

create policy read on public.user_role_assignments for select to authenticated
  using (app.has_permission(organization_id,'users.manage')
    or member_id in (select id from public.organization_members where user_id = auth.uid()));
create policy ins on public.user_role_assignments for insert to authenticated
  with check (app.has_permission(organization_id,'users.manage')
    and (role_code <> 'super_admin' or app.is_super_admin(organization_id)));
create policy del on public.user_role_assignments for delete to authenticated
  using (app.has_permission(organization_id,'users.manage')
    and (role_code <> 'super_admin' or app.is_super_admin(organization_id)));

-- Standaardpatroon: leesrecht en schrijfrecht per tabel
do $$ declare r record;
begin
  for r in select * from (values
    -- tabel, lezen: alle leden?, schrijfrecht
    ('departments',true,'employee.write'), ('job_positions',true,'employee.write'),
    ('clients',false,'location.manage'), ('work_locations',true,'location.manage'),
    ('location_geofences',true,'location.manage'), ('leave_types',true,'leave.manage'),
    ('announcements',true,'settings.manage'), ('app_settings',false,'settings.manage'),
    ('payroll_rules',false,'payroll.prepare'), ('payroll_periods',false,'payroll.prepare')
  ) v(t, members_read, perm) loop
    execute format('create policy read on public.%I for select to authenticated using (%s)', r.t,
      case when r.members_read then 'app.is_member(organization_id)'
           else format('app.has_permission(organization_id,%L)', r.perm) end);
    execute format('create policy ins on public.%I for insert to authenticated with check (app.has_permission(organization_id,%L))', r.t, r.perm);
    execute format('create policy upd on public.%I for update to authenticated using (app.has_permission(organization_id,%L)) with check (app.has_permission(organization_id,%L))', r.t, r.perm, r.perm);
  end loop;

  -- Gevoelige medewerkergegevens: alleen met het recht (en eventueel de medewerker zelf)
  for r in select * from (values
    ('employee_private_details','employee.private.read','employee.write',true),
    ('employment_contracts','contract.manage','contract.manage',true),
    ('employee_allowances','contract.manage','contract.manage',true),
    ('employee_bank_accounts','employee.bank.manage','employee.bank.manage',true),
    ('employee_documents','document.manage','document.manage',false)
  ) v(t, readp, writep, self) loop
    execute format('create policy read on public.%I for select to authenticated using (app.has_permission(organization_id,%L) %s)',
      r.t, r.readp, case when r.self then 'or employee_id = app.my_employee_id(organization_id)' else '' end);
    execute format('create policy ins on public.%I for insert to authenticated with check (app.has_permission(organization_id,%L))', r.t, r.writep);
    execute format('create policy upd on public.%I for update to authenticated using (app.has_permission(organization_id,%L)) with check (app.has_permission(organization_id,%L))', r.t, r.writep, r.writep);
  end loop;
end $$;

create policy read on public.employees for select to authenticated using (
  app.has_permission(organization_id,'employee.read_all')
  or id = app.my_employee_id(organization_id)
  or supervisor_id = app.my_employee_id(organization_id));
create policy ins on public.employees for insert to authenticated with check (app.has_permission(organization_id,'employee.write'));
create policy upd on public.employees for update to authenticated
  using (app.has_permission(organization_id,'employee.write')) with check (app.has_permission(organization_id,'employee.write'));

create policy read on public.schedules for select to authenticated using (
  app.has_permission(organization_id,'planning.manage') or (status='published' and app.is_member(organization_id)));
create policy ins on public.schedules for insert to authenticated with check (app.has_permission(organization_id,'planning.manage'));
create policy upd on public.schedules for update to authenticated
  using (app.has_permission(organization_id,'planning.manage')) with check (app.has_permission(organization_id,'planning.manage'));
create policy read on public.shifts for select to authenticated using (
  app.has_permission(organization_id,'planning.manage')
  or (exists (select 1 from public.schedules s where s.id = schedule_id and s.status='published')
      and (employee_id = app.my_employee_id(organization_id) or app.supervises(organization_id, employee_id))));
create policy ins on public.shifts for insert to authenticated with check (app.has_permission(organization_id,'planning.manage'));
create policy upd on public.shifts for update to authenticated
  using (app.has_permission(organization_id,'planning.manage')) with check (app.has_permission(organization_id,'planning.manage'));

create policy read on public.device_registrations for select to authenticated using (
  app.has_permission(organization_id,'settings.manage') or employee_id = app.my_employee_id(organization_id));
create policy ins on public.device_registrations for insert to authenticated with check (app.has_permission(organization_id,'settings.manage'));
create policy upd on public.device_registrations for update to authenticated
  using (app.has_permission(organization_id,'settings.manage')) with check (app.has_permission(organization_id,'settings.manage'));

create function app.can_see_attendance(org uuid, emp uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select app.has_permission(org,'attendance.read_all') or emp = app.my_employee_id(org) or app.supervises(org, emp)
$$;
revoke all on function app.can_see_attendance from public, anon;
grant execute on function app.can_see_attendance to authenticated;
create policy read on public.attendance_events for select to authenticated using (app.can_see_attendance(organization_id, employee_id));
create policy read on public.attendance_records for select to authenticated using (app.can_see_attendance(organization_id, employee_id));
create policy read on public.break_records for select to authenticated using (
  exists (select 1 from public.attendance_records r where r.id = attendance_record_id));
create policy read on public.attendance_adjustments for select to authenticated using (
  exists (select 1 from public.attendance_records r where r.id = attendance_record_id));
create policy read on public.attendance_photos for select to authenticated using (
  exists (select 1 from public.attendance_events e where e.id = event_id
    and (app.has_permission(e.organization_id,'attendance.read_all') or app.supervises(e.organization_id, e.employee_id))));

create policy read on public.leave_requests for select to authenticated using (
  app.has_permission(organization_id,'leave.manage') or employee_id = app.my_employee_id(organization_id)
  or app.supervises(organization_id, employee_id));
create policy ins on public.leave_requests for insert to authenticated with check (
  employee_id = app.my_employee_id(organization_id) and status = 'requested' and decided_by is null and decided_at is null);
create policy read on public.sick_leave_records for select to authenticated using (
  app.has_permission(organization_id,'sick.manage') or employee_id = app.my_employee_id(organization_id));
create policy ins on public.sick_leave_records for insert to authenticated with check (
  app.has_permission(organization_id,'sick.manage') or employee_id = app.my_employee_id(organization_id));
create policy upd on public.sick_leave_records for update to authenticated
  using (app.has_permission(organization_id,'sick.manage')) with check (app.has_permission(organization_id,'sick.manage'));

create policy read on public.payroll_runs for select to authenticated using (
  app.has_permission(organization_id,'payroll.prepare') or app.has_permission(organization_id,'payroll.approve'));
create policy read on public.payroll_items for select to authenticated using (
  app.has_permission(organization_id,'payroll.prepare') or app.has_permission(organization_id,'payroll.approve'));
create policy read on public.payslips for select to authenticated using (
  app.has_permission(organization_id,'payroll.prepare') or app.has_permission(organization_id,'payroll.approve')
  or (released_at is not null and employee_id = app.my_employee_id(organization_id)));

create policy own on public.notifications for select to authenticated using (
  member_id in (select id from public.organization_members where user_id = auth.uid() and status='active'));
create policy upd on public.notifications for update to authenticated using (
  member_id in (select id from public.organization_members where user_id = auth.uid() and status='active'));
create policy read on public.audit_logs for select to authenticated using (app.has_permission(organization_id,'audit.read'));
