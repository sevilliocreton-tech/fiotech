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
