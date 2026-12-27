-- FioTech: volledige database-installatie (module 1). Eenmalig uitvoeren in een LEEG Supabase-project.
-- Gaat er iets mis, dan wordt niets opgeslagen.
begin;
-- FioTech 0001: organisaties, gebruikers, rollen en rechten
create extension if not exists btree_gist;
create schema if not exists app;  -- interne functies, niet via de API beschikbaar

create function app.touch() returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at := now(); return new; end $$;

create table public.organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  country_code char(2) not null default 'SR',
  timezone text not null default 'America/Paramaribo',
  default_currency char(3) not null default 'SRD' check (default_currency in ('SRD','USD')),
  default_locale text not null default 'nl' check (default_locale in ('nl','en')),
  status text not null default 'active' check (status in ('active','suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  locale text not null default 'nl' check (locale in ('nl','en')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.organization_members (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  user_id uuid not null references auth.users(id),
  status text not null default 'active' check (status in ('invited','active','blocked')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, user_id),
  unique (organization_id, id)
);

create table public.roles (code text primary key, name_nl text not null, name_en text not null);
create table public.permissions (code text primary key, requires_mfa boolean not null default false);
create table public.role_permissions (
  role_code text references public.roles(code),
  permission_code text references public.permissions(code),
  primary key (role_code, permission_code)
);
create table public.user_role_assignments (
  organization_id uuid not null,
  member_id uuid not null,
  role_code text not null references public.roles(code),
  created_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  primary key (member_id, role_code),
  foreign key (organization_id, member_id) references public.organization_members(organization_id, id)
);

insert into public.roles values
 ('super_admin','Directeur / Super Admin','Director / Super Admin'),
 ('hr_manager','HR Manager','HR Manager'),
 ('project_manager','Projectmanager','Project Manager'),
 ('supervisor','Supervisor','Supervisor'),
 ('employee','Medewerker','Employee');

insert into public.permissions (code, requires_mfa) values
 ('org.manage',true),('users.manage',true),('settings.manage',true),('audit.read',true),
 ('employee.read_all',false),('employee.write',true),('employee.private.read',true),('employee.bank.manage',true),
 ('contract.manage',true),('document.manage',true),
 ('location.manage',false),('planning.manage',false),
 ('attendance.read_all',false),('attendance.review',false),('attendance.adjust',false),
 ('leave.manage',false),('leave.approve',false),('sick.manage',false),
 ('payroll.prepare',true),('payroll.approve',true),('report.read',false);

insert into public.role_permissions select 'super_admin', code from public.permissions;
insert into public.role_permissions select 'hr_manager', unnest(array[
 'employee.read_all','employee.write','employee.private.read','employee.bank.manage','contract.manage','document.manage',
 'attendance.read_all','attendance.review','attendance.adjust','leave.manage','leave.approve','sick.manage',
 'payroll.prepare','report.read']);
insert into public.role_permissions select 'project_manager', unnest(array[
 'employee.read_all','location.manage','planning.manage','attendance.read_all','report.read']);
insert into public.role_permissions select 'supervisor', unnest(array[
 'attendance.review','attendance.adjust','leave.approve']);

create function app.is_member(org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m
    where m.organization_id = org and m.user_id = auth.uid() and m.status = 'active')
$$;

-- Rechten met requires_mfa tellen alleen in een sessie met tweestapsverificatie (aal2).
create function app.has_permission(org uuid, perm text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.organization_members m
    join public.user_role_assignments a on a.member_id = m.id
    join public.role_permissions rp on rp.role_code = a.role_code
    join public.permissions p on p.code = rp.permission_code
    where m.organization_id = org and m.user_id = auth.uid() and m.status = 'active'
      and p.code = perm
      and (not p.requires_mfa or coalesce(auth.jwt() ->> 'aal','') = 'aal2'))
$$;

create function app.is_super_admin(org uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.organization_members m
    join public.user_role_assignments a on a.member_id = m.id
    where m.organization_id = org and m.user_id = auth.uid() and m.status='active'
      and a.role_code = 'super_admin' and coalesce(auth.jwt() ->> 'aal','') = 'aal2')
$$;
-- FioTech 0002: personeelsadministratie
-- Samengestelde foreign keys (organization_id, x_id) voorkomen verwijzingen tussen bedrijven.
create table public.departments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  name text not null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, name), unique (organization_id, id)
);
create table public.job_positions (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  name text not null,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, name), unique (organization_id, id)
);
create table public.employees (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  member_id uuid,
  employee_number text not null,
  first_name text not null,
  last_name text not null,
  work_phone text,
  department_id uuid,
  job_position_id uuid,
  supervisor_id uuid,
  status text not null default 'active' check (status in ('onboarding','active','inactive','terminated')),
  hired_on date, terminated_on date,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id),
  unique (organization_id, employee_number),
  unique (member_id),
  foreign key (organization_id, member_id) references public.organization_members(organization_id, id),
  foreign key (organization_id, department_id) references public.departments(organization_id, id),
  foreign key (organization_id, job_position_id) references public.job_positions(organization_id, id),
  foreign key (organization_id, supervisor_id) references public.employees(organization_id, id),
  check (supervisor_id is distinct from id)
);
create index on public.employees (organization_id, status);
create index on public.employees (supervisor_id);

-- Persoonsgegevens apart: supervisors en planners zien deze niet.
create table public.employee_private_details (
  employee_id uuid primary key,
  organization_id uuid not null,
  birth_date date, address text, private_phone text, private_email text,
  emergency_contact text,
  updated_at timestamptz not null default now(),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id)
);
create table public.employment_contracts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null,
  contract_type text not null check (contract_type in ('permanent','temporary','on_call','probation')),
  starts_on date not null, ends_on date,
  pay_type text not null check (pay_type in ('monthly','hourly')),
  amount numeric(14,4) not null check (amount >= 0),
  currency char(3) not null default 'SRD' check (currency in ('SRD','USD')),
  weekly_hours numeric(5,2),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  created_by uuid default auth.uid(),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  check (ends_on is null or ends_on >= starts_on),
  exclude using gist (employee_id with =, daterange(starts_on, ends_on, '[]') with &&)
);
create table public.employee_allowances (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null,
  kind text not null check (kind in ('transport','phone','representation','other')),
  amount numeric(14,2) not null check (amount >= 0),
  currency char(3) not null check (currency in ('SRD','USD')),
  valid_from date not null, valid_to date,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id)
);
create table public.employee_bank_accounts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null,
  bank_name text not null, account_number text not null, account_holder text not null,
  currency char(3) not null check (currency in ('SRD','USD')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id)
);
create unique index on public.employee_bank_accounts (employee_id, currency) where is_active;
create table public.employee_documents (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null,
  category text not null check (category in ('contract','identification','certificate','other')),
  storage_path text not null unique,  -- private bucket: <organization_id>/<employee_id>/<uuid>
  file_name text not null,
  created_at timestamptz not null default now(), created_by uuid default auth.uid(),
  archived_at timestamptz,
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  check (storage_path like organization_id::text || '/' || employee_id::text || '/%')
);

create function app.my_employee_id(org uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select e.id from public.employees e
  join public.organization_members m on m.id = e.member_id
  where e.organization_id = org and m.user_id = auth.uid() and m.status='active'
    and e.status <> 'terminated'
$$;
create function app.supervises(org uuid, emp uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.employees e
    where e.id = emp and e.organization_id = org and e.supervisor_id = app.my_employee_id(org))
$$;
-- FioTech 0003: klanten, werklocaties, geofences, roosters
create table public.clients (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  name text not null, is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id), unique (organization_id, name)
);
create table public.work_locations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  client_id uuid, name text not null, address text, is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, client_id) references public.clients(organization_id, id)
);
create table public.location_geofences (
  location_id uuid primary key,
  organization_id uuid not null,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  radius_m integer not null default 100 check (radius_m between 20 and 2000),
  max_accuracy_m integer not null default 50 check (max_accuracy_m > 0),
  updated_at timestamptz not null default now(),
  foreign key (organization_id, location_id) references public.work_locations(organization_id, id)
);
create table public.schedules (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  name text not null, period_start date not null, period_end date not null,
  status text not null default 'draft' check (status in ('draft','published','archived')),
  published_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id), check (period_end >= period_start)
);
create table public.shifts (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  schedule_id uuid not null, location_id uuid not null,
  employee_id uuid,  -- leeg = nog niet ingevulde dienst
  starts_at timestamptz not null, ends_at timestamptz not null,
  break_minutes integer not null default 0 check (break_minutes >= 0),
  status text not null default 'planned' check (status in ('planned','cancelled')),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, schedule_id) references public.schedules(organization_id, id),
  foreign key (organization_id, location_id) references public.work_locations(organization_id, id),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  check (ends_at > starts_at),
  exclude using gist (employee_id with =, tstzrange(starts_at, ends_at) with &&)
    where (status = 'planned' and employee_id is not null)
);
create index on public.shifts (organization_id, starts_at);
create index on public.shifts (employee_id, starts_at);
create index on public.shifts (location_id, starts_at);
-- FioTech 0004: aanwezigheid. Ruwe gebeurtenissen zijn onwijzigbaar.
create table public.device_registrations (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  kind text not null check (kind in ('personal','kiosk')),
  employee_id uuid, location_id uuid,
  label text not null, push_token text, revoked_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  foreign key (organization_id, location_id) references public.work_locations(organization_id, id),
  check ((kind='kiosk' and location_id is not null) or (kind='personal' and employee_id is not null))
);
create table public.attendance_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null,
  location_id uuid, shift_id uuid, device_id uuid,
  event_type text not null check (event_type in ('clock_in','clock_out')),
  idempotency_key uuid not null,
  device_time timestamptz not null,
  server_received_at timestamptz not null default now(),
  effective_time timestamptz not null,
  is_offline boolean not null default false,
  latitude double precision, longitude double precision,
  accuracy_m double precision, distance_m double precision,
  flags text[] not null default '{}',
  created_by uuid default auth.uid(),
  unique (organization_id, idempotency_key),
  unique (organization_id, id),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  foreign key (organization_id, location_id) references public.work_locations(organization_id, id),
  foreign key (organization_id, shift_id) references public.shifts(organization_id, id),
  foreign key (organization_id, device_id) references public.device_registrations(organization_id, id)
);
create index on public.attendance_events (organization_id, employee_id, effective_time);
create table public.attendance_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null,
  location_id uuid, shift_id uuid,
  work_date date not null,
  clock_in_event_id uuid not null unique, clock_out_event_id uuid unique,
  clock_in_at timestamptz not null, clock_out_at timestamptz,
  status text not null default 'open' check (status in ('open','pending','needs_review','approved','rejected')),
  reviewed_by uuid, reviewed_at timestamptz, review_note text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  foreign key (organization_id, clock_in_event_id) references public.attendance_events(organization_id, id),
  foreign key (organization_id, clock_out_event_id) references public.attendance_events(organization_id, id),
  check (clock_out_at is null or clock_out_at > clock_in_at)
);
-- hooguit een open registratie per medewerker
create unique index one_open_record on public.attendance_records (employee_id) where clock_out_at is null and status <> 'rejected';
create index on public.attendance_records (organization_id, work_date, status);
create table public.break_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, attendance_record_id uuid not null,
  starts_at timestamptz not null, ends_at timestamptz, is_paid boolean not null default false,
  foreign key (organization_id, attendance_record_id) references public.attendance_records(organization_id, id),
  check (ends_at is null or ends_at > starts_at)
);
create table public.attendance_photos (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, event_id uuid not null,
  storage_path text not null unique, delete_after date not null,
  created_at timestamptz not null default now(),
  foreign key (organization_id, event_id) references public.attendance_events(organization_id, id)
);
create table public.attendance_adjustments (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, attendance_record_id uuid not null,
  new_clock_in_at timestamptz not null, new_clock_out_at timestamptz not null,
  reason text not null check (length(trim(reason)) >= 5),
  status text not null default 'requested' check (status in ('requested','approved','rejected')),
  requested_by uuid not null default auth.uid(),
  decided_by uuid, decided_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (organization_id, attendance_record_id) references public.attendance_records(organization_id, id),
  check (new_clock_out_at > new_clock_in_at),
  check (decided_by is distinct from requested_by)  -- vier-ogenprincipe
);

create function app.distance_m(lat1 float8, lon1 float8, lat2 float8, lon2 float8) returns float8
language sql immutable set search_path = '' as $$
  select 2 * 6371000 * asin(sqrt(
    power(sin(radians(lat2-lat1)/2),2) +
    cos(radians(lat1))*cos(radians(lat2))*power(sin(radians(lon2-lon1)/2),2)))
$$;

-- Enige manier waarop een medewerker in- of uitklokt.
create function public.clock_event(
  p_org uuid, p_type text, p_key uuid, p_device_time timestamptz, p_location uuid,
  p_lat float8 default null, p_lon float8 default null, p_accuracy float8 default null,
  p_offline boolean default false
) returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_emp uuid := app.my_employee_id(p_org);
  v_old public.attendance_events;
  v_fence public.location_geofences;
  v_open public.attendance_records;
  v_flags text[] := '{}';
  v_dist float8; v_time timestamptz; v_event uuid; v_record uuid; v_shift uuid; v_tz text;
begin
  if v_emp is null then raise exception 'not_an_employee' using errcode = '42501'; end if;
  -- serialiseert gelijktijdige verzoeken van dezelfde medewerker
  perform pg_advisory_xact_lock(hashtextextended(v_emp::text, 0));

  select * into v_old from public.attendance_events where organization_id = p_org and idempotency_key = p_key;
  if found then
    if v_old.employee_id <> v_emp then raise exception 'key_conflict'; end if;
    return jsonb_build_object('event_id', v_old.id, 'flags', v_old.flags, 'replayed', true);
  end if;

  -- online: de servertijd telt. offline: apparaattijd, altijd ter beoordeling.
  if p_offline then
    v_time := p_device_time; v_flags := array_append(v_flags, 'offline');
    if p_device_time > now() + interval '5 minutes' then v_flags := array_append(v_flags, 'future_time'); v_time := now(); end if;
    if p_device_time < now() - interval '72 hours' then v_flags := array_append(v_flags, 'stale'); end if;
  else
    v_time := now();
    if abs(extract(epoch from (now() - p_device_time))) > 300 then v_flags := array_append(v_flags, 'clock_skew'); end if;
  end if;

  if not exists (select 1 from public.work_locations where id = p_location and organization_id = p_org and is_active)
  then raise exception 'unknown_location'; end if;
  select * into v_fence from public.location_geofences where location_id = p_location;
  if p_lat is null or p_lon is null then v_flags := array_append(v_flags, 'no_gps');
  elsif v_fence.location_id is null then v_flags := array_append(v_flags, 'no_geofence');
  else
    v_dist := app.distance_m(p_lat, p_lon, v_fence.latitude, v_fence.longitude);
    if v_dist > v_fence.radius_m then v_flags := array_append(v_flags, 'outside_geofence'); end if;
    if p_accuracy is null or p_accuracy > v_fence.max_accuracy_m then v_flags := array_append(v_flags, 'low_accuracy'); end if;
  end if;

  select id into v_shift from public.shifts
   where organization_id = p_org and employee_id = v_emp and location_id = p_location and status='planned'
     and v_time between starts_at - interval '2 hours' and ends_at + interval '2 hours'
   order by abs(extract(epoch from (starts_at - v_time))) limit 1;
  if v_shift is null then v_flags := array_append(v_flags, 'unscheduled'); end if;

  select * into v_open from public.attendance_records
   where employee_id = v_emp and clock_out_at is null and status <> 'rejected' for update;
  if p_type = 'clock_in' and v_open.id is not null then v_flags := array_append(v_flags, 'already_clocked_in'); end if;
  if p_type = 'clock_out' and v_open.id is null then v_flags := array_append(v_flags, 'no_open_record'); end if;
  if p_type = 'clock_out' and v_open.id is not null and v_time <= v_open.clock_in_at then v_flags := array_append(v_flags, 'out_of_order'); end if;

  insert into public.attendance_events (organization_id, employee_id, location_id, shift_id, event_type,
    idempotency_key, device_time, effective_time, is_offline, latitude, longitude, accuracy_m, distance_m, flags)
  values (p_org, v_emp, p_location, v_shift, p_type, p_key, p_device_time, v_time, p_offline,
    p_lat, p_lon, p_accuracy, v_dist, v_flags) returning id into v_event;

  select timezone into v_tz from public.organizations where id = p_org;
  if p_type = 'clock_in' and v_open.id is null then
    insert into public.attendance_records (organization_id, employee_id, location_id, shift_id, work_date, clock_in_event_id, clock_in_at)
    values (p_org, v_emp, p_location, v_shift, (v_time at time zone v_tz)::date, v_event, v_time) returning id into v_record;
  elsif p_type = 'clock_out' and v_open.id is not null and v_time > v_open.clock_in_at then
    update public.attendance_records r set clock_out_event_id = v_event, clock_out_at = v_time,
      status = case when cardinality(v_flags) > 0 or exists (
          select 1 from public.attendance_events e where e.id = r.clock_in_event_id and cardinality(e.flags) > 0)
        then 'needs_review' else 'pending' end
    where r.id = v_open.id returning r.id into v_record;
  end if;
  return jsonb_build_object('event_id', v_event, 'record_id', v_record, 'flags', v_flags, 'replayed', false);
end $$;

create function public.review_attendance(p_record uuid, p_approve boolean, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.attendance_records;
begin
  select * into r from public.attendance_records where id = p_record for update;
  if not found
     or not app.has_permission(r.organization_id, 'attendance.review')
     or not (app.has_permission(r.organization_id, 'attendance.read_all') or app.supervises(r.organization_id, r.employee_id))
  then raise exception 'forbidden' using errcode = '42501'; end if;
  if r.employee_id = app.my_employee_id(r.organization_id) then raise exception 'own_record' using errcode = '42501'; end if;
  if r.status not in ('pending','needs_review') then raise exception 'not_reviewable'; end if;
  update public.attendance_records set status = case when p_approve then 'approved' else 'rejected' end,
    reviewed_by = auth.uid(), reviewed_at = now(), review_note = p_note where id = p_record;
end $$;
-- FioTech 0005: verlof, ziekte en loon
create table public.leave_types (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  name_nl text not null, name_en text not null, is_paid boolean not null default true,
  annual_days numeric(5,2), is_active boolean not null default true,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id)
);
create table public.leave_requests (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null, leave_type_id uuid not null,
  starts_on date not null, ends_on date not null, note text,
  status text not null default 'requested' check (status in ('requested','approved','rejected','cancelled')),
  decided_by uuid, decided_at timestamptz, decision_reason text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  foreign key (organization_id, leave_type_id) references public.leave_types(organization_id, id),
  check (ends_on >= starts_on),
  exclude using gist (employee_id with =, daterange(starts_on, ends_on, '[]') with &&)
    where (status in ('requested','approved'))
);
-- Bewust geen velden voor diagnose of medische informatie.
create table public.sick_leave_records (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, employee_id uuid not null,
  starts_on date not null, expected_return_on date, ended_on date,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  check (ended_on is null or ended_on >= starts_on)
);

create table public.payroll_rules (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  code text not null,
  rule_type text not null check (rule_type in ('overtime','night','saturday','sunday','holiday','tax','deduction','other')),
  version integer not null, valid_from date not null, valid_to date,
  parameters jsonb not null,
  validated_by text, validated_at date,  -- externe validatie
  created_at timestamptz not null default now(), created_by uuid default auth.uid(),
  unique (organization_id, code, version), unique (organization_id, id),
  exclude using gist (organization_id with =, code with =, daterange(valid_from, valid_to, '[]') with &&)
);
create table public.payroll_periods (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  starts_on date not null, ends_on date not null,
  status text not null default 'open' check (status in ('open','closed')),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id), check (ends_on >= starts_on),
  exclude using gist (organization_id with =, daterange(starts_on, ends_on, '[]') with &&)
);
create table public.payroll_runs (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, period_id uuid not null,
  run_type text not null default 'regular' check (run_type in ('regular','correction')),
  status text not null default 'draft' check (status in ('draft','calculated','approved','finalized')),
  calculated_by uuid, calculated_at timestamptz, approved_by uuid, approved_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (organization_id, id),
  foreign key (organization_id, period_id) references public.payroll_periods(organization_id, id),
  check (approved_by is distinct from calculated_by or approved_by is null)
);
create table public.payroll_items (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, run_id uuid not null, employee_id uuid not null,
  kind text not null check (kind in ('base','overtime','surcharge','allowance','deduction','advance','tax','correction')),
  description text not null, quantity numeric(10,2), rate numeric(14,4),
  amount numeric(14,2) not null,
  currency char(3) not null check (currency in ('SRD','USD')),
  rule_id uuid,
  source jsonb not null default '{}',  -- momentopname van bronregistraties en tarieven
  created_at timestamptz not null default now(),
  foreign key (organization_id, run_id) references public.payroll_runs(organization_id, id),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id),
  foreign key (organization_id, rule_id) references public.payroll_rules(organization_id, id)
);
create index on public.payroll_items (run_id, employee_id);
create table public.payslips (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, run_id uuid not null, employee_id uuid not null,
  storage_path text not null unique, released_at timestamptz,
  created_at timestamptz not null default now(),
  unique (run_id, employee_id),
  foreign key (organization_id, run_id) references public.payroll_runs(organization_id, id),
  foreign key (organization_id, employee_id) references public.employees(organization_id, id)
);

create function app.guard_finalized_run() returns trigger language plpgsql set search_path = '' as $$
begin
  if old.status = 'finalized' then raise exception 'payroll_run_finalized'; end if;
  return coalesce(new, old);
end $$;
create trigger guard_run before update or delete on public.payroll_runs
  for each row execute function app.guard_finalized_run();
create function app.guard_finalized_items() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.payroll_runs where status in ('approved','finalized')
      and id in (case when tg_op <> 'INSERT' then old.run_id end, case when tg_op <> 'DELETE' then new.run_id end))
  then raise exception 'payroll_run_locked'; end if;
  return coalesce(new, old);
end $$;
create trigger guard_items before insert or update or delete on public.payroll_items
  for each row execute function app.guard_finalized_items();

create function public.decide_leave(p_request uuid, p_approve boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare r public.leave_requests;
begin
  select * into r from public.leave_requests where id = p_request for update;
  if not found
     or not app.has_permission(r.organization_id, 'leave.approve')
     or not (app.has_permission(r.organization_id, 'leave.manage') or app.supervises(r.organization_id, r.employee_id))
  then raise exception 'forbidden' using errcode = '42501'; end if;
  if r.employee_id = app.my_employee_id(r.organization_id) then raise exception 'own_request' using errcode = '42501'; end if;
  if r.status <> 'requested' then raise exception 'already_decided'; end if;
  update public.leave_requests set status = case when p_approve then 'approved' else 'rejected' end,
    decided_by = auth.uid(), decided_at = now(), decision_reason = p_reason where id = p_request;
end $$;
-- FioTech 0006: meldingen, instellingen, auditlog
create table public.announcements (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations(id),
  title text not null, body text not null, published_at timestamptz,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null, member_id uuid not null,
  message_key text not null, params jsonb not null default '{}',  -- vertaling in de client
  read_at timestamptz, created_at timestamptz not null default now(),
  foreign key (organization_id, member_id) references public.organization_members(organization_id, id)
);
create table public.app_settings (
  organization_id uuid not null references public.organizations(id),
  key text not null, value jsonb not null,
  updated_at timestamptz not null default now(),
  primary key (organization_id, key)
);
create table public.audit_logs (
  id bigint generated always as identity primary key,
  organization_id uuid not null,
  actor_id uuid, action text not null, table_name text not null, row_id text,
  old_data jsonb, new_data jsonb,
  created_at timestamptz not null default now()
);
create index on public.audit_logs (organization_id, created_at desc);

create function app.audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare o jsonb; n jsonb; j jsonb;
begin
  if tg_op <> 'INSERT' then o := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then n := to_jsonb(new); end if;
  -- gevoelige waarden niet in het log
  o := o - 'account_number'; n := n - 'account_number';
  j := coalesce(n, o);
  insert into public.audit_logs (organization_id, actor_id, action, table_name, row_id, old_data, new_data)
  values (coalesce(j->>'organization_id', j->>'id')::uuid, auth.uid(), tg_op, tg_table_name,
    coalesce(j->>'id', j->>'employee_id', j->>'member_id', j->>'location_id', j->>'key'), o, n);
  return null;
end $$;

do $$ declare t text;
begin
  foreach t in array array['organizations','organization_members','user_role_assignments','employees',
    'employee_private_details','employment_contracts','employee_allowances','employee_bank_accounts',
    'employee_documents','location_geofences','shifts','attendance_records','attendance_adjustments',
    'leave_requests','sick_leave_records','payroll_rules','payroll_periods','payroll_runs','payroll_items','app_settings']
  loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function app.audit()', t);
  end loop;
  -- updated_at automatisch bijwerken
  for t in select table_name from information_schema.columns where table_schema='public' and column_name='updated_at'
  loop
    execute format('create trigger touch before update on public.%I for each row execute function app.touch()', t);
  end loop;
end $$;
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
-- FioTech 0008: module 1 (inloggen, gebruikers en rollen)
create function app.new_user() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.user_profiles (id, display_name)
  values (new.id, coalesce(nullif(new.raw_user_meta_data->>'display_name',''), split_part(new.email,'@',1), 'gebruiker'))
  on conflict (id) do nothing;
  return new;
end $$;
create trigger fiotech_new_user after insert on auth.users for each row execute function app.new_user();

-- Alles wat de app na het inloggen nodig heeft. Rechten houden rekening met 2FA.
create function public.my_context() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'profile', (select jsonb_build_object('display_name', p.display_name, 'locale', p.locale)
                from public.user_profiles p where p.id = auth.uid()),
    'memberships', coalesce((select jsonb_agg(jsonb_build_object(
        'organization_id', o.id, 'organization_name', o.name, 'member_id', m.id, 'status', m.status,
        'roles', coalesce((select jsonb_agg(a.role_code order by a.role_code)
                   from public.user_role_assignments a where a.member_id = m.id), '[]'),
        'permissions', coalesce((select jsonb_agg(distinct rp.permission_code)
                   from public.user_role_assignments a
                   join public.role_permissions rp on rp.role_code = a.role_code
                   where a.member_id = m.id and m.status='active'
                     and app.has_permission(o.id, rp.permission_code)), '[]'),
        'mfa_required', exists (select 1 from public.user_role_assignments a
                   join public.role_permissions rp on rp.role_code = a.role_code
                   join public.permissions pm on pm.code = rp.permission_code
                   where a.member_id = m.id and pm.requires_mfa)
      ) order by o.name)
      from public.organization_members m join public.organizations o on o.id = m.organization_id
      where m.user_id = auth.uid() and m.status in ('invited','active') and o.status='active'), '[]'))
$$;

create function public.accept_invitation() returns void
language sql security definer set search_path = '' as $$
  update public.organization_members set status='active' where user_id = auth.uid() and status='invited'
$$;

create function app.require_user_admin(org uuid, roles text[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not app.has_permission(org,'users.manage') then raise exception 'forbidden' using errcode='42501'; end if;
  if 'super_admin' = any(roles) and not app.is_super_admin(org) then raise exception 'forbidden' using errcode='42501'; end if;
end $$;

create function public.list_members(p_org uuid)
returns table (member_id uuid, display_name text, email text, status text, roles text[])
language plpgsql stable security definer set search_path = '' as $$
begin
  perform app.require_user_admin(p_org, '{}');
  return query
    select m.id, p.display_name, u.email::text, m.status,
      array(select a.role_code from public.user_role_assignments a where a.member_id = m.id order by 1)
    from public.organization_members m
    join auth.users u on u.id = m.user_id
    left join public.user_profiles p on p.id = m.user_id
    where m.organization_id = p_org order by p.display_name;
end $$;

create function public.add_member(p_org uuid, p_user uuid, p_roles text[]) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_member uuid;
begin
  perform app.require_user_admin(p_org, p_roles);
  if cardinality(p_roles) = 0 then raise exception 'role_required'; end if;
  insert into public.organization_members (organization_id, user_id, status)
  values (p_org, p_user, 'invited') returning id into v_member;
  insert into public.user_role_assignments (organization_id, member_id, role_code)
  select p_org, v_member, unnest(p_roles);
  return v_member;
end $$;

create function public.set_member_roles(p_member uuid, p_roles text[]) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_old text[];
begin
  select organization_id into v_org from public.organization_members where id = p_member;
  select coalesce(array_agg(role_code), '{}') into v_old from public.user_role_assignments where member_id = p_member;
  perform app.require_user_admin(v_org, p_roles || v_old);
  if cardinality(p_roles) = 0 then raise exception 'role_required'; end if;
  delete from public.user_role_assignments where member_id = p_member and not (role_code = any(p_roles));
  insert into public.user_role_assignments (organization_id, member_id, role_code)
  select v_org, p_member, unnest(p_roles) on conflict do nothing;
end $$;

create function public.set_member_status(p_member uuid, p_status text) returns void
language plpgsql security definer set search_path = '' as $$
declare v_org uuid; v_old text[];
begin
  select organization_id into v_org from public.organization_members where id = p_member;
  select coalesce(array_agg(role_code), '{}') into v_old from public.user_role_assignments where member_id = p_member;
  perform app.require_user_admin(v_org, v_old);
  if p_status not in ('active','blocked') then raise exception 'invalid_status'; end if;
  update public.organization_members set status = p_status where id = p_member;
end $$;

-- Een organisatie mag nooit zonder actieve directeur komen te zitten.
create function app.keep_one_director() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v_org uuid := old.organization_id;
begin
  perform 1 from public.organizations where id = v_org for update;  -- voorkomt gelijktijdig verwijderen
  if not exists (select 1 from public.user_role_assignments a
      join public.organization_members m on m.id = a.member_id
      where a.organization_id = v_org and a.role_code='super_admin' and m.status='active')
  then raise exception 'last_director'; end if;
  return null;
end $$;
create trigger keep_director_roles after delete on public.user_role_assignments
  for each row when (old.role_code = 'super_admin') execute function app.keep_one_director();
create trigger keep_director_status after update of status on public.organization_members
  for each row when (old.status = 'active' and new.status <> 'active') execute function app.keep_one_director();

-- Rollen en lidmaatschap lopen voortaan alleen via bovenstaande functies.
revoke insert, update, delete on public.user_role_assignments, public.organization_members from authenticated;

revoke all on function public.my_context, public.accept_invitation, public.list_members,
  public.add_member, public.set_member_roles, public.set_member_status from public, anon;
grant execute on function public.my_context, public.accept_invitation, public.list_members,
  public.add_member, public.set_member_roles, public.set_member_status to authenticated;
revoke all on function app.new_user, app.require_user_admin, app.keep_one_director from public, anon, authenticated;
commit;
select 'FioTech database is geinstalleerd' as resultaat;
