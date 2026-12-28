-- Phase 2: academic cycles and role-specific, versioned form templates.
create table public.appraisal_cycles (
 id uuid primary key default gen_random_uuid(),
 institution_id uuid not null references public.institutions(id) on delete restrict,
 academic_year text not null,
 starts_on date,
 ends_on date,
 kra_kpi_deadline timestamptz,
 appraisal_deadline timestamptz,
 evidence_deadline timestamptz,
 is_active boolean not null default false,
 created_by uuid references public.profiles(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(institution_id,academic_year),
 check(ends_on is null or starts_on is null or ends_on>=starts_on)
);
create unique index appraisal_cycles_one_active_per_institution
 on public.appraisal_cycles(institution_id) where is_active;

create table public.appraisal_templates (
 id uuid primary key default gen_random_uuid(),
 cycle_id uuid not null references public.appraisal_cycles(id) on delete cascade,
 target_role_id uuid not null references public.roles(id),
 template_key text not null,
 version integer not null check(version>0),
 schema_version integer not null default 1 check(schema_version>0),
 template_definition jsonb not null default '{}'::jsonb,
 is_published boolean not null default false,
 created_by uuid references public.profiles(id),
 created_at timestamptz not null default now(),
 unique(cycle_id,target_role_id,template_key,version)
);
create index appraisal_templates_cycle_role_idx on public.appraisal_templates(cycle_id,target_role_id,is_published);

create trigger appraisal_cycles_touch_updated_at before update on public.appraisal_cycles
 for each row execute function public.touch_updated_at();

alter table public.appraisal_cycles enable row level security;
alter table public.appraisal_templates enable row level security;
create policy cycles_read_for_authenticated on public.appraisal_cycles
 for select to authenticated using(public.has_role('admin') or exists(
  select 1 from public.profiles p where p.id=auth.uid() and p.institution_id=appraisal_cycles.institution_id
   and p.account_status='approved'));
create policy cycles_admin_manage on public.appraisal_cycles
 for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));
create policy templates_read_for_authenticated on public.appraisal_templates
 for select to authenticated using(public.has_role('admin') or exists(
  select 1 from public.appraisal_cycles c join public.profiles p on p.institution_id=c.institution_id
  where c.id=appraisal_templates.cycle_id and p.id=auth.uid() and p.account_status='approved'));
create policy templates_admin_manage on public.appraisal_templates
 for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));

revoke all on public.appraisal_cycles,public.appraisal_templates from anon;
grant select on public.appraisal_cycles,public.appraisal_templates to authenticated;
grant insert,update,delete on public.appraisal_cycles,public.appraisal_templates to authenticated;

comment on table public.appraisal_templates is
 'Versioned templates can target future officer roles, but Version 1 form creation is restricted to Faculty by the form tables.';
