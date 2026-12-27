-- Phase 3: one Faculty KRA/KPI plan per academic cycle.
create table public.kra_kpi_forms (
 id uuid primary key default gen_random_uuid(),
 faculty_user_id uuid not null references public.profiles(id) on delete restrict,
 department_id uuid not null references public.departments(id) on delete restrict,
 cycle_id uuid not null references public.appraisal_cycles(id) on delete restrict,
 template_id uuid not null references public.appraisal_templates(id) on delete restrict,
 status text not null default 'draft' check(status in ('draft','submitted')),
 submitted_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(faculty_user_id,cycle_id),
 unique(id,faculty_user_id,department_id,cycle_id)
);
create table public.kra_kpi_items (
 id uuid primary key default gen_random_uuid(),
 form_id uuid not null references public.kra_kpi_forms(id) on delete cascade,
 item_key text not null check(item_key ~ '^[1-5][a-z]$'),
 serial_number text not null,
 category_name text not null,
 category_number smallint not null check(category_number between 1 and 5),
 kra_description text not null,
 planned_semester_1 text,
 planned_semester_2 text,
 faculty_remarks text,
 display_order integer not null default 0,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(form_id,item_key)
);
create table public.kra_kpi_reviews (
 id uuid primary key default gen_random_uuid(),
 item_id uuid not null references public.kra_kpi_items(id) on delete cascade,
 reviewer_user_id uuid not null references public.profiles(id) on delete restrict,
 review_period text not null check(review_period in ('semester_1','semester_2')),
 review_value text,
 comments text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(item_id,reviewer_user_id,review_period)
);
create table public.kra_kpi_signoffs (
 id uuid primary key default gen_random_uuid(),
 form_id uuid not null references public.kra_kpi_forms(id) on delete cascade,
 signoff_role text not null check(signoff_role in ('faculty','reporting_officer')),
 signer_user_id uuid not null references public.profiles(id) on delete restrict,
 declaration_text text,
 signed_at timestamptz not null default now(),
 unique(form_id,signoff_role)
);

create or replace function public.validate_faculty_form_template()
returns trigger language plpgsql set search_path=public,pg_temp as $$
declare v_faculty_role uuid; v_template_role uuid; v_template_cycle uuid; v_department uuid; v_active boolean;
begin
 select id into v_faculty_role from public.roles where key='faculty';
 select target_role_id,cycle_id into v_template_role,v_template_cycle
 from public.appraisal_templates where id=new.template_id;
 select department_id into v_department from public.profiles where id=new.faculty_user_id;
 select is_active into v_active from public.appraisal_cycles where id=new.cycle_id;
 if v_template_role is distinct from v_faculty_role or v_template_cycle is distinct from new.cycle_id then
   raise exception 'Version 1 KRA/KPI forms must use a Faculty template for the same cycle';
 end if;
 if new.faculty_user_id is distinct from auth.uid() and not public.has_role('admin') then
   raise exception 'Faculty can create only their own KRA/KPI plan';
 end if;
 if new.department_id is distinct from v_department then raise exception 'Form department must match Faculty profile'; end if;
 if not coalesce(v_active,false) and not public.has_role('admin') then raise exception 'An active cycle is required'; end if;
 return new;
end $$;
create trigger kra_kpi_form_validate before insert or update of faculty_user_id,department_id,cycle_id,template_id
 on public.kra_kpi_forms for each row execute function public.validate_faculty_form_template();
create trigger kra_kpi_forms_touch_updated_at before update on public.kra_kpi_forms
 for each row execute function public.touch_updated_at();
create trigger kra_kpi_items_touch_updated_at before update on public.kra_kpi_items
 for each row execute function public.touch_updated_at();
create trigger kra_kpi_reviews_touch_updated_at before update on public.kra_kpi_reviews
 for each row execute function public.touch_updated_at();

create or replace function public.submit_kra_kpi_form(p_form_id uuid)
returns public.kra_kpi_forms language plpgsql security definer set search_path=public,pg_temp as $$
declare v_form public.kra_kpi_forms;
begin
 update public.kra_kpi_forms set status='submitted',submitted_at=now()
 where id=p_form_id and faculty_user_id=auth.uid() and status='draft'
 returning * into v_form;
 if not found then raise exception 'Draft KRA/KPI form not found or inaccessible'; end if;
 return v_form;
end $$;

alter table public.kra_kpi_forms enable row level security;
alter table public.kra_kpi_items enable row level security;
alter table public.kra_kpi_reviews enable row level security;
alter table public.kra_kpi_signoffs enable row level security;

create policy kra_forms_read on public.kra_kpi_forms for select to authenticated
 using(faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(department_id));
create policy kra_forms_insert_own on public.kra_kpi_forms for insert to authenticated
 with check(faculty_user_id=auth.uid() and public.has_role('faculty'));
create policy kra_forms_update_own_draft on public.kra_kpi_forms for update to authenticated
 using(faculty_user_id=auth.uid() and status='draft') with check(faculty_user_id=auth.uid() and status='draft');
create policy kra_forms_admin on public.kra_kpi_forms for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy kra_items_read on public.kra_kpi_items for select to authenticated using(exists(
 select 1 from public.kra_kpi_forms f where f.id=form_id and
 (f.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(f.department_id))));
create policy kra_items_manage_own_draft on public.kra_kpi_items for all to authenticated using(exists(
 select 1 from public.kra_kpi_forms f where f.id=form_id and f.faculty_user_id=auth.uid() and f.status='draft'))
 with check(exists(select 1 from public.kra_kpi_forms f where f.id=form_id and f.faculty_user_id=auth.uid() and f.status='draft'));
create policy kra_items_admin on public.kra_kpi_items for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));

create policy kra_reviews_read on public.kra_kpi_reviews for select to authenticated using(exists(
 select 1 from public.kra_kpi_items i join public.kra_kpi_forms f on f.id=i.form_id where i.id=item_id and
 (f.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(f.department_id))));
create policy kra_reviews_hod_manage on public.kra_kpi_reviews for all to authenticated using(
 public.has_role('reporting_officer') and exists(select 1 from public.kra_kpi_items i join public.kra_kpi_forms f on f.id=i.form_id
 where i.id=item_id and public.is_department_officer(f.department_id,'reporting_officer')))
 with check(public.has_role('reporting_officer') and exists(
 select 1 from public.kra_kpi_items i join public.kra_kpi_forms f on f.id=i.form_id
 where i.id=item_id and reviewer_user_id=auth.uid() and public.is_department_officer(f.department_id,'reporting_officer')));
create policy kra_reviews_admin on public.kra_kpi_reviews for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

create policy kra_signoffs_read on public.kra_kpi_signoffs for select to authenticated using(exists(
 select 1 from public.kra_kpi_forms f where f.id=form_id and
 (f.faculty_user_id=auth.uid() or public.has_role('admin') or public.is_department_officer(f.department_id))));
create policy kra_signoffs_sign_own on public.kra_kpi_signoffs for insert to authenticated with check(
 signer_user_id=auth.uid() and (
 (signoff_role='faculty' and exists(select 1 from public.kra_kpi_forms f where f.id=form_id and f.faculty_user_id=auth.uid()))
 or (signoff_role='reporting_officer' and public.has_role('reporting_officer') and exists(
 select 1 from public.kra_kpi_forms f where f.id=form_id and public.is_department_officer(f.department_id,'reporting_officer')))));
create policy kra_signoffs_admin on public.kra_kpi_signoffs for all to authenticated
 using(public.has_role('admin')) with check(public.has_role('admin'));

revoke all on public.kra_kpi_forms,public.kra_kpi_items,public.kra_kpi_reviews,public.kra_kpi_signoffs from anon;
grant select,insert,update on public.kra_kpi_forms,public.kra_kpi_items to authenticated;
grant select,insert,update on public.kra_kpi_reviews,public.kra_kpi_signoffs to authenticated;
revoke all on function public.submit_kra_kpi_form(uuid) from public,anon;
grant execute on function public.submit_kra_kpi_form(uuid) to authenticated;

comment on table public.kra_kpi_items is 'Faculty-defined planning values for existing UI items 1a through 5g; HoD review values are stored separately.';
