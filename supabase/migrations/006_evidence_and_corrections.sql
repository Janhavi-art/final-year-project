-- Phase 5: private evidence metadata, links, HoD verification and correction/unlock history.
create table public.evidence_categories (
 id uuid primary key default gen_random_uuid(),
 institution_id uuid references public.institutions(id) on delete cascade,
 name text not null,
 is_active boolean not null default true,
 created_at timestamptz not null default now(),
 unique(institution_id,name)
);
create table public.evidence_files (
 id uuid primary key default gen_random_uuid(),
 faculty_user_id uuid not null references public.profiles(id) on delete restrict,
 department_id uuid not null references public.departments(id) on delete restrict,
 appraisal_id uuid not null references public.appraisals(id) on delete cascade,
 category_id uuid references public.evidence_categories(id) on delete set null,
 file_name text not null,
 storage_path text unique,
 content_type text,
 byte_size bigint check(byte_size is null or byte_size>=0),
 description text,
 external_url text,
 verification_status text not null default 'pending' check(verification_status in ('pending','verified','rejected')),
 uploaded_by uuid not null references public.profiles(id),
 uploaded_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(storage_path is not null or external_url is not null),
 unique(id,faculty_user_id,department_id,appraisal_id)
);
create index evidence_files_faculty_appraisal_idx on public.evidence_files(faculty_user_id,appraisal_id);
create table public.evidence_links (
 id uuid primary key default gen_random_uuid(),
 evidence_id uuid not null references public.evidence_files(id) on delete cascade,
 kra_kpi_item_id uuid references public.kra_kpi_items(id) on delete cascade,
 activity_entry_id uuid references public.appraisal_activity_entries(id) on delete cascade,
 section_data_id uuid references public.appraisal_section_data(id) on delete cascade,
 linked_by uuid not null references public.profiles(id),
 linked_at timestamptz not null default now(),
 check((kra_kpi_item_id is not null)::integer + (activity_entry_id is not null)::integer + (section_data_id is not null)::integer = 1)
);
create table public.evidence_verifications (
 id uuid primary key default gen_random_uuid(),
 evidence_id uuid not null references public.evidence_files(id) on delete cascade,
 verifier_user_id uuid not null references public.profiles(id),
 decision text not null check(decision in ('verified','rejected')),
 remarks text,
 verified_at timestamptz not null default now()
);
create index evidence_verifications_history_idx on public.evidence_verifications(evidence_id,verified_at desc);
create table public.evidence_change_requests (
 id uuid primary key default gen_random_uuid(),
 evidence_id uuid not null references public.evidence_files(id) on delete cascade,
 requested_by uuid not null references public.profiles(id),
 request_note text not null,
 request_status text not null default 'requested' check(request_status in ('requested','resubmitted','closed')),
 requested_at timestamptz not null default now(),
 resubmitted_at timestamptz,
 closed_at timestamptz,
 check((request_status='requested' and resubmitted_at is null) or
       (request_status<>'requested' and resubmitted_at is not null))
);
create index evidence_change_requests_open_idx on public.evidence_change_requests(evidence_id,request_status);

create trigger evidence_files_touch_updated_at before update on public.evidence_files
 for each row execute function public.touch_updated_at();

create or replace function public.verify_evidence(p_evidence_id uuid,p_decision text,p_remarks text default null)
returns public.evidence_verifications language plpgsql security definer set search_path=public,pg_temp as $$
declare v_evidence public.evidence_files; v_result public.evidence_verifications;
begin
 if p_decision not in ('verified','rejected') then raise exception 'Decision must be verified or rejected'; end if;
 select * into v_evidence from public.evidence_files where id=p_evidence_id for update;
 if not found or not public.is_department_officer(v_evidence.department_id,'reporting_officer') then
  raise exception 'HoD/Reporting Officer access required for this department';
 end if;
 update public.evidence_files set verification_status=p_decision where id=p_evidence_id;
 insert into public.evidence_verifications(evidence_id,verifier_user_id,decision,remarks)
 values(p_evidence_id,auth.uid(),p_decision,p_remarks) returning * into v_result;
 return v_result;
end $$;

create or replace function public.request_evidence_change(p_evidence_id uuid,p_request_note text)
returns public.evidence_change_requests language plpgsql security definer set search_path=public,pg_temp as $$
declare v_evidence public.evidence_files; v_appraisal public.appraisals; v_request public.evidence_change_requests;
begin
 if nullif(trim(p_request_note),'') is null then raise exception 'A correction reason is required'; end if;
 select * into v_evidence from public.evidence_files where id=p_evidence_id for update;
 if not found or not public.is_department_officer(v_evidence.department_id,'reporting_officer') then
  raise exception 'HoD/Reporting Officer access required for this department';
 end if;
 select * into v_appraisal from public.appraisals where id=v_evidence.appraisal_id for update;
 if v_appraisal.status not in ('submitted','resubmitted','changes_requested') then
  raise exception 'Evidence corrections can be requested only after submission';
 end if;
 if exists(select 1 from public.evidence_change_requests where evidence_id=p_evidence_id and request_status='requested') then
  raise exception 'An open correction request already exists for this evidence';
 end if;
 insert into public.evidence_change_requests(evidence_id,requested_by,request_note)
 values(p_evidence_id,auth.uid(),trim(p_request_note)) returning * into v_request;
 if v_appraisal.status<>'changes_requested' then
  update public.appraisals set status='changes_requested' where id=v_appraisal.id;
 end if;
 return v_request;
end $$;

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
 select * into v_appraisal from public.appraisals where id=v_evidence.appraisal_id for update;
 if not exists(select 1 from public.evidence_change_requests r join public.evidence_files e on e.id=r.evidence_id
   where e.appraisal_id=v_appraisal.id and r.request_status='requested') then
  update public.appraisals set status='resubmitted',resubmitted_at=now() where id=v_appraisal.id and status='changes_requested';
 end if;
 return v_request;
end $$;

create or replace function public.lock_appraisal(p_appraisal_id uuid)
returns public.appraisals language plpgsql security definer set search_path=public,pg_temp as $$
declare v_appraisal public.appraisals;
begin
 select * into v_appraisal from public.appraisals where id=p_appraisal_id for update;
 if not found or not public.is_department_officer(v_appraisal.department_id,'reporting_officer') then
  raise exception 'HoD/Reporting Officer access required for this department';
 end if;
 if v_appraisal.status<>'resubmitted' then raise exception 'Only a resubmitted appraisal can be locked'; end if;
 update public.appraisals set status='locked',locked_at=now() where id=p_appraisal_id returning * into v_appraisal;
 return v_appraisal;
end $$;

-- Evidence objects are private. Object path convention: <faculty-auth-uid>/<evidence-uuid>/<filename>.
insert into storage.buckets(id,name,public) values('faculty-evidence','faculty-evidence',false)
on conflict(id) do update set public=false;

alter table public.evidence_categories enable row level security;
alter table public.evidence_files enable row level security;
alter table public.evidence_links enable row level security;
alter table public.evidence_verifications enable row level security;
alter table public.evidence_change_requests enable row level security;

create policy evidence_categories_read on public.evidence_categories for select to authenticated
 using(is_active or public.has_role('admin'));
create policy evidence_categories_admin on public.evidence_categories for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy evidence_files_read on public.evidence_files for select to authenticated
 using(faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(department_id));
create policy evidence_files_insert_own on public.evidence_files for insert to authenticated with check(
 faculty_user_id=auth.uid() and uploaded_by=auth.uid() and exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.department_id=department_id and a.status='draft'));
create policy evidence_files_update_when_editable on public.evidence_files for update to authenticated using(
 faculty_user_id=auth.uid() and (
 exists(select 1 from public.appraisals a where a.id=appraisal_id and a.status='draft' and a.faculty_user_id=auth.uid())
 or exists(select 1 from public.evidence_change_requests r where r.evidence_id=id and r.request_status='requested')))
 with check(faculty_user_id=auth.uid() and (
 exists(select 1 from public.appraisals a where a.id=appraisal_id and a.status='draft' and a.faculty_user_id=auth.uid())
 or exists(select 1 from public.evidence_change_requests r where r.evidence_id=id and r.request_status='requested')));
create policy evidence_files_delete_when_editable on public.evidence_files for delete to authenticated using(
 faculty_user_id=auth.uid() and (
 exists(select 1 from public.appraisals a where a.id=appraisal_id and a.status='draft' and a.faculty_user_id=auth.uid())
 or exists(select 1 from public.evidence_change_requests r where r.evidence_id=id and r.request_status='requested')));
create policy evidence_files_admin on public.evidence_files for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy evidence_links_read on public.evidence_links for select to authenticated using(exists(
 select 1 from public.evidence_files e where e.id=evidence_id and
 (e.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(e.department_id))));
create policy evidence_links_faculty_manage on public.evidence_links for all to authenticated using(exists(
 select 1 from public.evidence_files e join public.appraisals a on a.id=e.appraisal_id
 where e.id=evidence_id and e.faculty_user_id=auth.uid() and a.status='draft'))
 with check(exists(select 1 from public.evidence_files e join public.appraisals a on a.id=e.appraisal_id
 where e.id=evidence_id and e.faculty_user_id=auth.uid() and a.status='draft'));
create policy evidence_links_admin on public.evidence_links for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy evidence_verifications_read on public.evidence_verifications for select to authenticated using(exists(
 select 1 from public.evidence_files e where e.id=evidence_id and
 (e.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(e.department_id))));
create policy evidence_verifications_hod_insert on public.evidence_verifications for insert to authenticated with check(
 verifier_user_id=auth.uid() and public.has_role('reporting_officer') and exists(
 select 1 from public.evidence_files e where e.id=evidence_id and public.is_department_officer(e.department_id,'reporting_officer')));
create policy evidence_verifications_admin on public.evidence_verifications for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy evidence_change_requests_read on public.evidence_change_requests for select to authenticated using(exists(
 select 1 from public.evidence_files e where e.id=evidence_id and
 (e.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(e.department_id))));
create policy evidence_change_requests_hod_insert on public.evidence_change_requests for insert to authenticated with check(
 requested_by=auth.uid() and public.has_role('reporting_officer') and exists(
 select 1 from public.evidence_files e where e.id=evidence_id and public.is_department_officer(e.department_id,'reporting_officer')));
create policy evidence_change_requests_admin on public.evidence_change_requests for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

-- Storage reads are scoped through evidence metadata; uploads/deletes are Faculty-owned and status-gated.
create policy evidence_objects_read on storage.objects for select to authenticated using(
 bucket_id='faculty-evidence' and exists(select 1 from public.evidence_files e
 where e.storage_path=name and (e.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(e.department_id))));
create policy evidence_objects_insert on storage.objects for insert to authenticated with check(
 bucket_id='faculty-evidence' and (storage.foldername(name))[1]=auth.uid()::text
 and exists(select 1 from public.evidence_files e join public.appraisals a on a.id=e.appraisal_id
 where e.id=(storage.foldername(name))[2]::uuid and e.faculty_user_id=auth.uid()
 and (a.status='draft' or exists(select 1 from public.evidence_change_requests r
  where r.evidence_id=e.id and r.request_status='requested'))));
create policy evidence_objects_update on storage.objects for update to authenticated using(
 bucket_id='faculty-evidence' and (storage.foldername(name))[1]=auth.uid()::text
 and exists(select 1 from public.evidence_files e join public.appraisals a on a.id=e.appraisal_id
 where e.id=(storage.foldername(name))[2]::uuid and e.faculty_user_id=auth.uid()
 and (a.status='draft' or exists(select 1 from public.evidence_change_requests r
  where r.evidence_id=e.id and r.request_status='requested'))))
 with check(bucket_id='faculty-evidence' and (storage.foldername(name))[1]=auth.uid()::text);
create policy evidence_objects_delete on storage.objects for delete to authenticated using(
 bucket_id='faculty-evidence' and (storage.foldername(name))[1]=auth.uid()::text
 and exists(select 1 from public.evidence_files e join public.appraisals a on a.id=e.appraisal_id
 where e.id=(storage.foldername(name))[2]::uuid and e.faculty_user_id=auth.uid()
 and (a.status='draft' or exists(select 1 from public.evidence_change_requests r
  where r.evidence_id=e.id and r.request_status='requested'))));

revoke all on public.evidence_categories,public.evidence_files,public.evidence_links,
 public.evidence_verifications,public.evidence_change_requests from anon;
grant select,insert,update,delete on public.evidence_categories,public.evidence_files,public.evidence_links to authenticated;
grant select,insert on public.evidence_verifications,public.evidence_change_requests to authenticated;
revoke all on function public.verify_evidence(uuid,text,text),
 public.request_evidence_change(uuid,text),public.resubmit_evidence_correction(uuid),public.lock_appraisal(uuid) from public,anon;
grant execute on function public.verify_evidence(uuid,text,text),
 public.request_evidence_change(uuid,text),public.resubmit_evidence_correction(uuid),public.lock_appraisal(uuid) to authenticated;

comment on table public.evidence_change_requests is 'HoD-issued unlock/correction history. Only the targeted evidence item is editable while the request is open.';
comment on table public.evidence_files is 'Private file metadata. Use the private faculty-evidence Storage bucket and signed URLs only.';
