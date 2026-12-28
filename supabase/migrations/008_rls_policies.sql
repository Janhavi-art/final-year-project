-- Phase 8: final authorization hardening and V1 correction edge cases.
-- Anonymous users may discover active institution/department names for the public registration form only.
create policy institutions_public_registration_read on public.institutions
 for select to anon using(is_active);
create policy departments_public_registration_read on public.departments
 for select to anon using(is_active);
grant select on public.institutions,public.departments to anon;

-- A user may not self-promote or change institution/department/account state.
-- Column-level grants already exclude these fields; this trigger is defense in depth.
create or replace function public.guard_profile_access_fields()
returns trigger language plpgsql set search_path=public,pg_temp as $$
begin
 if auth.uid() is not null and old.id=auth.uid() and not public.has_role('admin') then
  if new.institution_id is distinct from old.institution_id
   or new.department_id is distinct from old.department_id
   or new.account_status is distinct from old.account_status then
   raise exception 'Institution, department and approval status are Admin-managed';
  end if;
 end if;
 return new;
end $$;
create trigger profiles_guard_access before update on public.profiles
 for each row execute function public.guard_profile_access_fields();

-- Department officer assignment must agree with the Admin-assigned role.
create or replace function public.validate_department_officer_assignment()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare v_key text;
begin
 select key into v_key from public.roles where id=new.officer_role_id;
 if v_key not in ('reporting_officer','reviewing_officer') then
  raise exception 'Only Reporting Officer or Reviewing Officer can be assigned to a department';
 end if;
 if not exists(select 1 from public.user_role_assignments a where a.user_id=new.user_id and a.role_id=new.officer_role_id) then
  raise exception 'Assign the matching user role before assigning department access';
 end if;
 return new;
end $$;
create trigger officer_assignment_validate before insert or update of user_id,officer_role_id
 on public.department_officer_assignments for each row execute function public.validate_department_officer_assignment();

-- Faculty can edit claims only while Draft; HoD can edit assessed values only.
create or replace function public.guard_activity_mark_updates()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare v_owner uuid; v_department uuid; v_status public.appraisal_status;
begin
 select faculty_user_id,department_id,status into v_owner,v_department,v_status
 from public.appraisals where id=new.appraisal_id;
 if public.has_role('admin') then return new; end if;
 if auth.uid()=v_owner then
  if v_status<>'draft' then raise exception 'Faculty activity claims are locked after submission'; end if;
  if new.assessed_marks is distinct from old.assessed_marks then raise exception 'Faculty cannot modify HoD assessed marks'; end if;
  return new;
 end if;
 if public.is_department_officer(v_department,'reporting_officer') then
  if new.claimed_marks is distinct from old.claimed_marks
    or new.max_marks is distinct from old.max_marks
    or new.activity_label is distinct from old.activity_label
    or new.details is distinct from old.details then
   raise exception 'HoD may assess marks but cannot change Faculty claimed activity data';
  end if;
  return new;
 end if;
 raise exception 'No permission to update this appraisal activity';
end $$;
create trigger appraisal_activity_marks_guard before update on public.appraisal_activity_entries
 for each row execute function public.guard_activity_mark_updates();

create or replace function public.guard_score_mark_updates()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare v_owner uuid; v_department uuid; v_status public.appraisal_status;
begin
 select faculty_user_id,department_id,status into v_owner,v_department,v_status
 from public.appraisals where id=new.appraisal_id;
 if public.has_role('admin') then return new; end if;
 if auth.uid()=v_owner then
  if v_status<>'draft' then raise exception 'Faculty scores are locked after submission'; end if;
  if new.assessed_score is distinct from old.assessed_score then raise exception 'Faculty cannot modify HoD assessed scores'; end if;
  return new;
 end if;
 if public.is_department_officer(v_department,'reporting_officer') then
  if new.claimed_score is distinct from old.claimed_score
    or new.max_score is distinct from old.max_score
    or new.criterion_name is distinct from old.criterion_name
    or new.criterion_code is distinct from old.criterion_code then
   raise exception 'HoD may assess scores but cannot change Faculty claimed scores';
  end if;
  return new;
 end if;
 raise exception 'No permission to update this appraisal score';
end $$;
create trigger appraisal_score_marks_guard before update on public.appraisal_score_items
 for each row execute function public.guard_score_mark_updates();

-- The caller can update metadata only; the file owner, cycle and verification status are immutable here.
create or replace function public.guard_evidence_file_update()
returns trigger language plpgsql set search_path=public,pg_temp as $$
begin
 if public.has_role('admin') then return new; end if;
 if auth.uid() is distinct from old.faculty_user_id then raise exception 'Only the Faculty owner may edit evidence metadata'; end if;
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
create trigger evidence_files_guard_update before update on public.evidence_files
 for each row execute function public.guard_evidence_file_update();

create or replace function public.guard_evidence_file_insert()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare v_profile public.profiles; v_appraisal public.appraisals;
begin
 select * into v_profile from public.profiles where id=auth.uid();
 select * into v_appraisal from public.appraisals where id=new.appraisal_id;
 if new.faculty_user_id is distinct from auth.uid() or new.uploaded_by is distinct from auth.uid() then
  raise exception 'Evidence must be uploaded by its Faculty owner';
 end if;
 if v_appraisal.faculty_user_id is distinct from auth.uid() or v_appraisal.department_id is distinct from v_profile.department_id then
  raise exception 'Evidence must belong to the Faculty member and their appraisal';
 end if;
 if v_appraisal.status<>'draft' then raise exception 'Evidence can be added only while the appraisal is Draft'; end if;
 new.department_id:=v_profile.department_id;
 new.verification_status:='pending';
 if new.storage_path is not null and new.storage_path !~ ('^'||auth.uid()::text||'/'||new.id::text||'/') then
  raise exception 'Evidence storage path must follow <user-id>/<evidence-id>/<filename>';
 end if;
 return new;
end $$;
create trigger evidence_files_guard_insert before insert on public.evidence_files
 for each row execute function public.guard_evidence_file_insert();

-- Correct the correlated reference to the evidence row in the editable-state policy.
drop policy if exists evidence_files_update_when_editable on public.evidence_files;
create policy evidence_files_update_when_editable on public.evidence_files for update to authenticated using(
 faculty_user_id=auth.uid() and (
  exists(select 1 from public.appraisals a where a.id=appraisal_id and a.status='draft' and a.faculty_user_id=auth.uid())
  or exists(select 1 from public.evidence_change_requests r where r.evidence_id=evidence_files.id and r.request_status='requested')))
 with check(faculty_user_id=auth.uid() and (
  exists(select 1 from public.appraisals a where a.id=appraisal_id and a.status='draft' and a.faculty_user_id=auth.uid())
  or exists(select 1 from public.evidence_change_requests r where r.evidence_id=evidence_files.id and r.request_status='requested')));
drop policy if exists evidence_files_delete_when_editable on public.evidence_files;
create policy evidence_files_delete_when_editable on public.evidence_files for delete to authenticated using(
 faculty_user_id=auth.uid() and exists(
  select 1 from public.appraisals a where a.id=appraisal_id and a.status='draft' and a.faculty_user_id=auth.uid()));

-- A corrected evidence item returns to Pending HoD verification when Faculty resubmits.
create or replace function public.resubmit_evidence_correction(p_request_id uuid)
returns public.evidence_change_requests language plpgsql security definer set search_path=public,pg_temp as $$
declare v_request public.evidence_change_requests; v_evidence public.evidence_files; v_appraisal public.appraisals;
begin
 select * into v_request from public.evidence_change_requests where id=p_request_id for update;
 if not found then raise exception 'Correction request not found'; end if;
 select * into v_evidence from public.evidence_files where id=v_request.evidence_id for update;
 if v_evidence.faculty_user_id<>auth.uid() then raise exception 'Only the evidence owner can resubmit this correction'; end if;
 if v_request.request_status<>'requested' then raise exception 'Correction request is not open'; end if;
 update public.evidence_change_requests set request_status='resubmitted',resubmitted_at=now()
 where id=p_request_id returning * into v_request;
 update public.evidence_files set verification_status='pending' where id=v_evidence.id;
 select * into v_appraisal from public.appraisals where id=v_evidence.appraisal_id for update;
 if not exists(select 1 from public.evidence_change_requests r join public.evidence_files e on e.id=r.evidence_id
   where e.appraisal_id=v_appraisal.id and r.request_status='requested') then
  update public.appraisals set status='resubmitted',resubmitted_at=now() where id=v_appraisal.id and status='changes_requested';
 end if;
 return v_request;
end $$;

-- Status changes are performed only through controlled RPCs. Faculty never has UPDATE access to status columns.
revoke update on public.appraisals from authenticated;
revoke update on public.appraisal_activity_entries from authenticated;
revoke update on public.appraisal_score_items from authenticated;
revoke update on public.evidence_files from authenticated;
grant update(details,claimed_marks,activity_label,display_order) on public.appraisal_activity_entries to authenticated;
grant update(assessed_marks) on public.appraisal_activity_entries to authenticated;
grant update(criterion_name,claimed_score,display_order) on public.appraisal_score_items to authenticated;
grant update(assessed_score) on public.appraisal_score_items to authenticated;
grant update(file_name,storage_path,content_type,byte_size,description,external_url,category_id)
 on public.evidence_files to authenticated;

-- Reviewing Officers remain read-only. They receive no write policies or correction/sign-off functions.
comment on function public.lock_appraisal(uuid) is 'HoD-only V1 lock after Faculty correction resubmission. No Principal/Reviewing Officer workflow is implemented.';
