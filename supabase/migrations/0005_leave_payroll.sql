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
