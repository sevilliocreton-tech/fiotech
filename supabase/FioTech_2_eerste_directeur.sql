-- Eenmalig, in de Supabase SQL-editor. Maak eerst de gebruiker aan onder Authentication.
do $$
declare v_email text := 'VUL_HIER_HET_EMAILADRES_IN';
        v_user uuid; v_org uuid; v_member uuid;
begin
  select id into v_user from auth.users where email = v_email;
  if v_user is null then raise exception 'Gebruiker % bestaat niet', v_email; end if;
  if exists (select 1 from public.organizations) then raise exception 'Er bestaat al een organisatie'; end if;
  insert into public.organizations (name) values ('Joshmer Cleaning NV') returning id into v_org;
  insert into public.organization_members (organization_id, user_id) values (v_org, v_user) returning id into v_member;
  insert into public.user_role_assignments (organization_id, member_id, role_code) values (v_org, v_member, 'super_admin');
end $$;
