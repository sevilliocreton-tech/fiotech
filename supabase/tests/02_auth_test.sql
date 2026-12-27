\set ON_ERROR_STOP on
\set QUIET on
delete from t.results;
insert into auth.users(id,email) values (t.id(7),'nieuw@example.test');
select t.check('profiel wordt automatisch aangemaakt', exists(select 1 from user_profiles where id=t.id(7) and display_name='nieuw'));
set role authenticated;
select t.login(1,'aal1');
select t.check('directeur zonder 2FA heeft geen gebruikersbeheer', not (my_context()->'memberships'->0->'permissions') ? 'users.manage');
select t.check('2FA is verplicht voor directeur', (my_context()->'memberships'->0->>'mfa_required')::boolean);
select t.fails('ledenlijst geweigerd zonder 2FA', $q$select * from list_members(t.id(1001))$q$);
select t.login(1,'aal2');
select t.check('directeur met 2FA ziet ledenlijst', (select count(*)=5 from list_members(t.id(1001))));
select t.check('directeur nodigt medewerker uit', add_member(t.id(1001), t.id(7), '{employee}') is not null);
select t.fails('laatste directeur kan niet worden geblokkeerd', $q$select set_member_status(t.id(101),'blocked')$q$);
select t.fails('laatste directeursrol kan niet worden verwijderd', $q$select set_member_roles(t.id(101),'{employee}')$q$);
select t.fails('lid zonder rol is niet toegestaan', $q$select set_member_roles(t.id(104),'{}')$q$);
select t.fails('ledenbeheer ander bedrijf geweigerd', $q$select set_member_status(t.id(106),'blocked')$q$);
select t.fails('rechtstreeks rollen invoegen geweigerd', $q$insert into user_role_assignments(organization_id,member_id,role_code) values (t.id(1001),t.id(104),'hr_manager')$q$);
select t.login(7);
select t.check('uitgenodigde heeft nog geen rechten', my_context()->'memberships'->0->>'status'='invited' and not exists(select 1 from employees));
select accept_invitation();
select t.check('na accepteren actief', my_context()->'memberships'->0->>'status'='active');
select t.login(2,'aal2');
select t.fails('HR mag geen gebruikers beheren', $q$select set_member_roles(t.id(102),'{super_admin}')$q$);
select t.login(1,'aal2');
select set_member_status(t.id(104),'blocked');
select t.login(4);
select t.check('geblokkeerd account ziet niets', not exists(select 1 from employees) and jsonb_array_length(my_context()->'memberships')=0);
reset role;
set role anon;
select set_config('request.jwt.claims','{}',false) \g /dev/null
do $$ begin perform public.my_context(); raise exception 'anon_mag_dit_niet'; exception when insufficient_privilege then null; end $$;
reset role;
\pset tuples_only on
\pset format unaligned
select case when ok then 'OK   ' else 'FOUT ' end || name from t.results order by n;
select 'module 1: ' || count(*) filter (where ok) || ' van ' || count(*) from t.results;
