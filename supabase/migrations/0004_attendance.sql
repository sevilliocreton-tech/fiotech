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
