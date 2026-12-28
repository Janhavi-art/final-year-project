begin;
select plan(5);
select ok((select relrowsecurity from pg_class where oid='public.profiles'::regclass), 'profiles has RLS enabled');
select ok((select relrowsecurity from pg_class where oid='public.kra_kpi_forms'::regclass), 'KRA/KPI forms have RLS enabled');
select ok((select relrowsecurity from pg_class where oid='public.appraisals'::regclass), 'appraisals have RLS enabled');
select ok(exists(select 1 from pg_policies where schemaname='public' and tablename='profiles' and policyname='profiles_read'), 'profile read policy is present');
select ok(has_function_privilege('authenticated','public.submit_appraisal(uuid)','EXECUTE'), 'authenticated Faculty can call the controlled submit function');
select * from finish();
rollback;
