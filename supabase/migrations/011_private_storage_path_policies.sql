-- Storage policy tightening: every object key must equal the evidence metadata path.
drop policy if exists evidence_objects_insert on storage.objects;
create policy evidence_objects_insert on storage.objects
for insert to authenticated
with check (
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
);

drop policy if exists evidence_objects_delete on storage.objects;
create policy evidence_objects_delete on storage.objects
for delete to authenticated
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
);

-- Match the metadata path during object replacement as well.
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
   and e.storage_path=name
   and e.faculty_user_id=auth.uid()
   and (
    a.status='draft'
    or exists(select 1 from public.evidence_change_requests r
      where r.evidence_id=e.id and r.request_status='requested')
   )
 )
);
