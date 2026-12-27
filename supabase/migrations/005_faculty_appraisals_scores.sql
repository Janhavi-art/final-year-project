-- Phase 4: Faculty appraisals, Sections I-VI, scores and draft/submission history.
do $$ begin create type public.appraisal_status as enum ('draft','submitted','changes_requested','resubmitted','locked');
exception when duplicate_object then null; end $$;

create table public.appraisals (
 id uuid primary key default gen_random_uuid(),
 faculty_user_id uuid not null references public.profiles(id) on delete restrict,
 department_id uuid not null references public.departments(id) on delete restrict,
 cycle_id uuid not null references public.appraisal_cycles(id) on delete restrict,
 template_id uuid not null references public.appraisal_templates(id) on delete restrict,
 status public.appraisal_status not null default 'draft',
 submitted_at timestamptz,
 resubmitted_at timestamptz,
 locked_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(faculty_user_id,cycle_id),
 unique(id,faculty_user_id,department_id,cycle_id)
);
create table public.appraisal_section_data (
 id uuid primary key default gen_random_uuid(),
 appraisal_id uuid not null references public.appraisals(id) on delete cascade,
 section_key text not null check(section_key in ('I','II','III','IV','V','VI')),
 schema_version integer not null default 1 check(schema_version>0),
 section_data jsonb not null default '{}'::jsonb,
 updated_by uuid references public.profiles(id),
 updated_at timestamptz not null default now(),
 unique(appraisal_id,section_key)
);
create table public.appraisal_activity_entries (
 id uuid primary key default gen_random_uuid(),
 appraisal_id uuid not null references public.appraisals(id) on delete cascade,
 section_key text not null,
 table_ref text not null,
 activity_key text,
 activity_label text not null,
 details jsonb not null default '{}'::jsonb,
 max_marks numeric(9,2) check(max_marks is null or max_marks>=0),
 claimed_marks numeric(9,2) not null default 0 check(claimed_marks>=0),
 assessed_marks numeric(9,2) check(assessed_marks is null or assessed_marks>=0),
 display_order integer not null default 0,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index appraisal_activity_entries_appraisal_idx on public.appraisal_activity_entries(appraisal_id,section_key,table_ref);
create table public.appraisal_score_items (
 id uuid primary key default gen_random_uuid(),
 appraisal_id uuid not null references public.appraisals(id) on delete cascade,
 section_key text not null default 'IV' check(section_key in ('IV','V','VI')),
 criterion_code text not null check(criterion_code in ('A','B','C','D','E','F','G')),
 criterion_name text not null,
 max_score numeric(9,2) not null check(max_score>=0),
 claimed_score numeric(9,2) not null default 0 check(claimed_score>=0),
 assessed_score numeric(9,2) check(assessed_score is null or assessed_score>=0),
 display_order integer not null default 0,
 updated_at timestamptz not null default now(),
 unique(appraisal_id,section_key,criterion_code)
);
create table public.appraisal_assessments (
 id uuid primary key default gen_random_uuid(),
 appraisal_id uuid not null references public.appraisals(id) on delete cascade,
 assessment_type text not null check(assessment_type in ('faculty_claim','hod_assessment')),
 activity_entry_id uuid references public.appraisal_activity_entries(id) on delete cascade,
 score_item_id uuid references public.appraisal_score_items(id) on delete cascade,
 score_value numeric(9,2) not null check(score_value>=0),
 comments text,
 assessed_by uuid not null references public.profiles(id),
 created_at timestamptz not null default now(),
 check((activity_entry_id is not null)::integer + (score_item_id is not null)::integer = 1)
);
create index appraisal_assessments_appraisal_idx on public.appraisal_assessments(appraisal_id,assessment_type);
create table public.appraisal_signoffs (
 id uuid primary key default gen_random_uuid(),
 appraisal_id uuid not null references public.appraisals(id) on delete cascade,
 signoff_role text not null check(signoff_role in ('faculty','reporting_officer','reviewing_officer','admin')),
 signer_user_id uuid not null references public.profiles(id),
 declaration_text text,
 signed_at timestamptz not null default now(),
 unique(appraisal_id,signoff_role)
);
create table public.appraisal_status_history (
 id uuid primary key default gen_random_uuid(),
 appraisal_id uuid not null references public.appraisals(id) on delete cascade,
 previous_status public.appraisal_status,
 new_status public.appraisal_status not null,
 changed_by uuid references public.profiles(id),
 reason text,
 changed_at timestamptz not null default now()
);
create index appraisal_status_history_appraisal_idx on public.appraisal_status_history(appraisal_id,changed_at desc);

create or replace function public.validate_faculty_appraisal_template()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare v_faculty_role uuid; v_template_role uuid; v_template_cycle uuid; v_department uuid; v_active boolean;
begin
 select id into v_faculty_role from public.roles where key='faculty';
 select target_role_id,cycle_id into v_template_role,v_template_cycle from public.appraisal_templates where id=new.template_id;
 select department_id into v_department from public.profiles where id=new.faculty_user_id;
 select is_active into v_active from public.appraisal_cycles where id=new.cycle_id;
 if v_template_role is distinct from v_faculty_role or v_template_cycle is distinct from new.cycle_id then
  raise exception 'Version 1 appraisals must use a Faculty template for the same cycle';
 end if;
 if new.faculty_user_id is distinct from auth.uid() and not public.has_role('admin') then raise exception 'Faculty can create only their own appraisal'; end if;
 if new.department_id is distinct from v_department then raise exception 'Appraisal department must match Faculty profile'; end if;
 if not coalesce(v_active,false) and not public.has_role('admin') then raise exception 'An active cycle is required'; end if;
 return new;
end $$;
create trigger appraisal_template_validate before insert or update of faculty_user_id,department_id,cycle_id,template_id
 on public.appraisals for each row execute function public.validate_faculty_appraisal_template();
create trigger appraisals_touch_updated_at before update on public.appraisals
 for each row execute function public.touch_updated_at();

create or replace function public.record_appraisal_status_change()
returns trigger language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if tg_op='INSERT' then
  insert into public.appraisal_status_history(appraisal_id,previous_status,new_status,changed_by,reason)
  values(new.id,null,new.status,coalesce(auth.uid(),new.faculty_user_id),'Appraisal created');
 elsif new.status is distinct from old.status then
  insert into public.appraisal_status_history(appraisal_id,previous_status,new_status,changed_by)
  values(new.id,old.status,new.status,auth.uid());
 end if;
 return new;
end $$;
create trigger appraisals_status_history after insert or update of status on public.appraisals
 for each row execute function public.record_appraisal_status_change();

create or replace function public.submit_appraisal(p_appraisal_id uuid)
returns public.appraisals language plpgsql security definer set search_path=public,pg_temp as $$
declare v_appraisal public.appraisals;
begin
 update public.appraisals set status='submitted',submitted_at=now()
 where id=p_appraisal_id and faculty_user_id=auth.uid() and status='draft'
 returning * into v_appraisal;
 if not found then raise exception 'Draft appraisal not found or inaccessible'; end if;
 return v_appraisal;
end $$;

create trigger appraisal_section_touch_updated_at before update on public.appraisal_section_data
 for each row execute function public.touch_updated_at();
create trigger appraisal_activity_touch_updated_at before update on public.appraisal_activity_entries
 for each row execute function public.touch_updated_at();
create trigger appraisal_score_touch_updated_at before update on public.appraisal_score_items
 for each row execute function public.touch_updated_at();

alter table public.appraisals enable row level security;
alter table public.appraisal_section_data enable row level security;
alter table public.appraisal_activity_entries enable row level security;
alter table public.appraisal_score_items enable row level security;
alter table public.appraisal_assessments enable row level security;
alter table public.appraisal_signoffs enable row level security;
alter table public.appraisal_status_history enable row level security;

create policy appraisals_read on public.appraisals for select to authenticated using(
 faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(department_id));
create policy appraisals_insert_own on public.appraisals for insert to authenticated with check(
 faculty_user_id=auth.uid() and public.has_role('faculty'));
create policy appraisals_update_own_draft on public.appraisals for update to authenticated
 using(faculty_user_id=auth.uid() and status='draft') with check(faculty_user_id=auth.uid() and status='draft');
create policy appraisals_admin on public.appraisals for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));

create policy appraisal_sections_read on public.appraisal_section_data for select to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and
 (a.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(a.department_id))));
create policy appraisal_sections_faculty_edit on public.appraisal_section_data for all to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'))
 with check(exists(select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'));
create policy appraisal_sections_admin on public.appraisal_section_data for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy appraisal_activities_read on public.appraisal_activity_entries for select to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and
 (a.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(a.department_id))));
create policy appraisal_activities_faculty_insert on public.appraisal_activity_entries for insert to authenticated with check(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'));
create policy appraisal_activities_faculty_update on public.appraisal_activity_entries for update to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'))
 with check(exists(select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'));
create policy appraisal_activities_hod_assess on public.appraisal_activity_entries for update to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and public.is_department_officer(a.department_id,'reporting_officer')))
 with check(exists(select 1 from public.appraisals a where a.id=appraisal_id and public.is_department_officer(a.department_id,'reporting_officer')));
create policy appraisal_activities_admin on public.appraisal_activity_entries for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));

create policy appraisal_scores_read on public.appraisal_score_items for select to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and
 (a.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(a.department_id))));
create policy appraisal_scores_faculty_insert on public.appraisal_score_items for insert to authenticated with check(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'));
create policy appraisal_scores_faculty_update on public.appraisal_score_items for update to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'))
 with check(exists(select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'));
create policy appraisal_scores_hod_assess on public.appraisal_score_items for update to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and public.is_department_officer(a.department_id,'reporting_officer')))
 with check(exists(select 1 from public.appraisals a where a.id=appraisal_id and public.is_department_officer(a.department_id,'reporting_officer')));
create policy appraisal_scores_admin on public.appraisal_score_items for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));

create policy appraisal_assessments_read on public.appraisal_assessments for select to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and
 (a.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(a.department_id))));
create policy appraisal_claims_faculty_insert on public.appraisal_assessments for insert to authenticated with check(
 assessment_type='faculty_claim' and assessed_by=auth.uid() and exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'));
create policy appraisal_hod_assessment_insert on public.appraisal_assessments for insert to authenticated with check(
 assessment_type='hod_assessment' and assessed_by=auth.uid() and public.has_role('reporting_officer') and exists(
 select 1 from public.appraisals a where a.id=appraisal_id and public.is_department_officer(a.department_id,'reporting_officer')));
create policy appraisal_assessments_admin on public.appraisal_assessments for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy appraisal_signoffs_read on public.appraisal_signoffs for select to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and
 (a.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(a.department_id))));
create policy appraisal_signoffs_faculty_insert on public.appraisal_signoffs for insert to authenticated with check(
 signoff_role='faculty' and signer_user_id=auth.uid() and exists(
 select 1 from public.appraisals a where a.id=appraisal_id and a.faculty_user_id=auth.uid() and a.status='draft'));
create policy appraisal_signoffs_admin on public.appraisal_signoffs for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy appraisal_history_read on public.appraisal_status_history for select to authenticated using(exists(
 select 1 from public.appraisals a where a.id=appraisal_id and
 (a.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(a.department_id))));
create policy appraisal_history_admin on public.appraisal_status_history for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

revoke all on public.appraisals,public.appraisal_section_data,public.appraisal_activity_entries,
 public.appraisal_score_items,public.appraisal_assessments,public.appraisal_signoffs,public.appraisal_status_history from anon;
grant select,insert,update on public.appraisals,public.appraisal_section_data,public.appraisal_activity_entries,
 public.appraisal_score_items to authenticated;
grant select,insert on public.appraisal_assessments,public.appraisal_signoffs to authenticated;
grant select on public.appraisal_status_history to authenticated;
grant update(details,claimed_marks,activity_label,max_marks,display_order) on public.appraisal_activity_entries to authenticated;
grant update(assessed_marks) on public.appraisal_activity_entries to authenticated;
grant update(criterion_name,max_score,claimed_score,display_order) on public.appraisal_score_items to authenticated;
grant update(assessed_score) on public.appraisal_score_items to authenticated;
revoke all on function public.submit_appraisal(uuid) from public,anon;
grant execute on function public.submit_appraisal(uuid) to authenticated;

comment on table public.appraisal_section_data is 'Versioned JSON data for unique fields across Sections I-VI; common activities and scores remain relational.';
comment on table public.appraisal_assessments is 'Faculty claim and HoD assessment are separate records. Officer policies cannot edit Faculty claim records.';
