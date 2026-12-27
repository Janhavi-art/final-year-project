begin;
select plan(4);
select ok((select relrowsecurity from pg_class where oid='public.appraisals'::regclass), 'appraisals have RLS enabled');
select ok((select reloptions @> array['security_invoker=true'] from pg_class where oid='public.department_faculty_dashboard'::regclass), 'department dashboard view runs as invoker');
select ok(not exists(select 1 from pg_policies where schemaname='public' and tablename='appraisals' and cmd in ('INSERT','UPDATE','DELETE') and policyname ilike '%review%'), 'no Reviewing Officer appraisal write policy exists');
select ok(not exists(select 1 from pg_policies where schemaname='public' and tablename='evidence_files' and cmd in ('INSERT','UPDATE','DELETE') and policyname ilike '%reviewing%'), 'no Reviewing Officer evidence write policy exists');
select * from finish();
rollback;
