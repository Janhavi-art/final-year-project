begin;
select plan(5);
select ok(exists(select 1 from pg_policies where schemaname='public' and tablename='departments' and policyname='departments_admin'), 'Admin department management policy exists');
select ok(exists(select 1 from pg_policies where schemaname='public' and tablename='appraisal_cycles' and policyname='cycles_admin_manage'), 'Admin cycle management policy exists');
select ok(exists(select 1 from pg_policies where schemaname='public' and tablename='appraisal_templates' and policyname='templates_admin_manage'), 'Admin template management policy exists');
select ok(has_function_privilege('authenticated','public.admin_review_registration(uuid,text,text)','EXECUTE'), 'authenticated requests can reach the RPC whose body enforces Admin role');
select ok(exists(select 1 from pg_trigger where tgname='on_auth_user_created_faculty_profile' and not tgisinternal), 'new auth users are provisioned through the Faculty registration trigger');
select * from finish();
rollback;
