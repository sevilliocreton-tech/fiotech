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
