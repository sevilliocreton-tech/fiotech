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
