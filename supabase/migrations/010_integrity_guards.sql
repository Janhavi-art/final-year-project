-- Phase 9: cross-record integrity and trusted RPC update guards.
-- SECURITY DEFINER RPCs are owned by the migration role and must be able to update
-- verification fields while ordinary Faculty updates remain column- and row-limited.
create or replace function public.guard_evidence_file_update()
returns trigger language plpgsql set search_path=public,pg_temp as $$
begin
 if current_user='postgres' then return new; end if;
 if public.has_role('admin') then return new; end if;
 if auth.uid() is distinct from old.faculty_user_id then
  raise exception 'Only the Faculty owner may edit evidence metadata';
 end if;
 if new.faculty_user_id is distinct from old.faculty_user_id
  or new.department_id is distinct from old.department_id
  or new.appraisal_id is distinct from old.appraisal_id
  or new.uploaded_by is distinct from old.uploaded_by
  or new.uploaded_at is distinct from old.uploaded_at
  or new.verification_status is distinct from old.verification_status then
  raise exception 'Evidence ownership, appraisal and verification status cannot be changed by Faculty';
 end if;
 if new.storage_path is not null and new.storage_path !~ ('^'||auth.uid()::text||'/'||old.id::text||'/') then
  raise exception 'Evidence storage path must remain in the owner/evidence folder';
 end if;
 return new;
end $$;

create or replace function public.guard_evidence_link_integrity()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare
 v_evidence public.evidence_files;
 v_target_faculty uuid;
 v_target_department uuid;
 v_target_appraisal uuid;
begin
 select * into v_evidence from public.evidence_files where id=new.evidence_id;
 if not found then raise exception 'Evidence record not found'; end if;
 if current_user <> 'postgres' and not public.has_role('admin')
   and new.linked_by is distinct from auth.uid() then
  raise exception 'Evidence links must be created by the signed-in user';
 end if;

 if new.kra_kpi_item_id is not null then
  select f.faculty_user_id,f.department_id,null::uuid
    into v_target_faculty,v_target_department,v_target_appraisal
  from public.kra_kpi_items i
  join public.kra_kpi_forms f on f.id=i.form_id
  where i.id=new.kra_kpi_item_id;
 elsif new.activity_entry_id is not null then
  select a.faculty_user_id,a.department_id,a.id
    into v_target_faculty,v_target_department,v_target_appraisal
  from public.appraisal_activity_entries e
  join public.appraisals a on a.id=e.appraisal_id
  where e.id=new.activity_entry_id;
 elsif new.section_data_id is not null then
  select a.faculty_user_id,a.department_id,a.id
    into v_target_faculty,v_target_department,v_target_appraisal
  from public.appraisal_section_data s
  join public.appraisals a on a.id=s.appraisal_id
  where s.id=new.section_data_id;
 end if;

 if v_target_faculty is null
  or v_target_faculty is distinct from v_evidence.faculty_user_id
  or v_target_department is distinct from v_evidence.department_id then
  raise exception 'Evidence links must point to a record belonging to the same Faculty member and department';
 end if;

 if v_target_appraisal is not null
   and v_target_appraisal is distinct from v_evidence.appraisal_id then
  raise exception 'Appraisal activity and section evidence links must belong to the same appraisal';
 end if;
 return new;
end $$;
create trigger evidence_links_integrity
before insert or update on public.evidence_links
for each row execute function public.guard_evidence_link_integrity();

create or replace function public.guard_appraisal_assessment_integrity()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare
 v_appraisal public.appraisals;
begin
 select * into v_appraisal from public.appraisals where id=new.appraisal_id;
 if not found then raise exception 'Appraisal record not found'; end if;
 if new.assessment_type='faculty_claim' then
  if new.assessed_by is distinct from v_appraisal.faculty_user_id
   or v_appraisal.status<>'draft' then
   raise exception 'Faculty claims can be added only by the Faculty owner while Draft';
  end if;
 elsif new.assessment_type='hod_assessment' then
  if not public.is_department_officer(v_appraisal.department_id,'reporting_officer') then
   raise exception 'Only the assigned HoD/Reporting Officer can assess this appraisal';
  end if;
 end if;

 if new.activity_entry_id is not null and not exists(
  select 1 from public.appraisal_activity_entries e
  where e.id=new.activity_entry_id and e.appraisal_id=new.appraisal_id
 ) then raise exception 'Assessment activity must belong to the same appraisal'; end if;
 if new.score_item_id is not null and not exists(
  select 1 from public.appraisal_score_items s
  where s.id=new.score_item_id and s.appraisal_id=new.appraisal_id
 ) then raise exception 'Assessment score must belong to the same appraisal'; end if;

 if current_user <> 'postgres' and new.assessed_by is distinct from auth.uid() then
  raise exception 'Assessment actor must match the authenticated user';
 end if;
 return new;
end $$;
create trigger appraisal_assessments_integrity
before insert or update on public.appraisal_assessments
for each row execute function public.guard_appraisal_assessment_integrity();

-- Storage object replacement is permitted only for the matching evidence record
-- and only while its appraisal is Draft or an open correction request exists.
drop policy if exists evidence_objects_update on storage.objects;
create policy evidence_objects_update on storage.objects
for update to authenticated
using (
 bucket_id='faculty-evidence'
 and (storage.foldername(name))[1]=auth.uid()::text
 and exists(
  select 1 from public.evidence_files e
  join public.appraisals a on a.id=e.appraisal_id
  where e.id=(storage.foldername(name))[2]::uuid
   and e.storage_path=name
   and e.faculty_user_id=auth.uid()
   and (
    a.status='draft'
    or exists(select 1 from public.evidence_change_requests r
      where r.evidence_id=e.id and r.request_status='requested')
   )
 )
)
with check (
 bucket_id='faculty-evidence'
 and (storage.foldername(name))[1]=auth.uid()::text
 and exists(
  select 1 from public.evidence_files e
  join public.appraisals a on a.id=e.appraisal_id
  where e.id=(storage.foldername(name))[2]::uuid
   and e.faculty_user_id=auth.uid()
   and (
    a.status='draft'
    or exists(select 1 from public.evidence_change_requests r
      where r.evidence_id=e.id and r.request_status='requested')
   )
 )
);

alter table public.kra_kpi_forms
 add constraint kra_kpi_forms_form_metadata_object
 check (jsonb_typeof(form_metadata)='object');
