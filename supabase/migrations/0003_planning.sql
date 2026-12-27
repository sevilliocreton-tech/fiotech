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
