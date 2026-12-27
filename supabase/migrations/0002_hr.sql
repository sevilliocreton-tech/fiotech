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
