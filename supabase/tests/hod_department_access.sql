begin;
select plan(5);
select ok(has_function_privilege('authenticated','public.is_department_officer(uuid,text)','EXECUTE'), 'department officer check is available to policies and authenticated requests');
select ok(has_function_privilege('authenticated','public.verify_evidence(uuid,text,text)','EXECUTE'), 'authenticated role can call evidence verification RPC');
select ok(has_function_privilege('authenticated','public.request_evidence_change(uuid,text)','EXECUTE'), 'authenticated role can request evidence correction');
select ok(has_function_privilege('authenticated','public.lock_appraisal(uuid)','EXECUTE'), 'authenticated role can call appraisal lock RPC');
select ok(exists(select 1 from pg_policies where schemaname='public' and tablename='appraisal_activity_entries' and policyname='appraisal_activities_hod_assess'), 'HoD assessment policy is present');
select * from finish();
rollback;
