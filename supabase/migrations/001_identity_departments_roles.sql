-- Phase 1: institution identity, departments, strict roles and user profiles.
create extension if not exists pgcrypto;
do $$ begin create type public.account_status as enum ('pending_admin_approval','approved','rejected');
exception when duplicate_object then null; end $$;

create table public.institutions (
 id uuid primary key default gen_random_uuid(), name text not null, code text not null unique,
 is_active boolean not null default true, created_at timestamptz not null default now()
);
create table public.departments (
 id uuid primary key default gen_random_uuid(), institution_id uuid not null references public.institutions(id),
 name text not null, code text not null, is_active boolean not null default true,
 created_at timestamptz not null default now(), unique(institution_id,code), unique(institution_id,name), unique(id,institution_id)
);
create table public.roles (
 id uuid primary key default gen_random_uuid(), key text not null unique
 check(key in ('faculty','reporting_officer','reviewing_officer','admin')), display_name text not null unique
);
insert into public.roles(key,display_name) values
 ('faculty','Faculty'),('reporting_officer','Reporting Officer'),
 ('reviewing_officer','Reviewing Officer'),('admin','Admin') on conflict(key) do nothing;

create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 institution_id uuid references public.institutions(id), department_id uuid references public.departments(id),
 full_name text not null, official_email text not null, personal_email text,
 designation text, cadre text check(cadre is null or cadre in ('P','AssoP','AP','Sr Lec','Lec')),
 employee_id text, gender text, date_of_birth date, joining_date date,
 experience_in_institution numeric(6,2) check(experience_in_institution is null or experience_in_institution>=0),
 experience_outside_institution numeric(6,2) check(experience_outside_institution is null or experience_outside_institution>=0),
 industry_experience numeric(6,2) check(industry_experience is null or industry_experience>=0),
 qualifications text, specializations text, certifications text, avatar_storage_path text,
 account_status public.account_status not null default 'pending_admin_approval',
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index profiles_official_email_ci_idx on public.profiles(lower(official_email));
create unique index profiles_employee_id_ci_idx on public.profiles(lower(employee_id)) where employee_id is not null;

create table public.user_role_assignments (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 role_id uuid not null references public.roles(id), assigned_by uuid references public.profiles(id),
 assigned_at timestamptz not null default now(), unique(user_id,role_id)
);
create table public.department_officer_assignments (
 id uuid primary key default gen_random_uuid(), department_id uuid not null references public.departments(id),
 user_id uuid not null references public.profiles(id) on delete cascade,
 officer_role_id uuid not null references public.roles(id), is_active boolean not null default true,
 assigned_by uuid references public.profiles(id), starts_on date, ends_on date,
 created_at timestamptz not null default now(),
 check(ends_on is null or starts_on is null or ends_on>=starts_on),
 unique(department_id,user_id,officer_role_id)
);

create or replace function public.touch_updated_at()
returns trigger language plpgsql set search_path=public,pg_temp as $$
begin new.updated_at:=now(); return new; end $$;
create trigger profiles_touch_updated_at before update on public.profiles
for each row execute function public.touch_updated_at();

create or replace function public.has_role(p_role_key text)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.user_role_assignments a join public.roles r on r.id=a.role_id
 join public.profiles p on p.id=a.user_id where a.user_id=auth.uid() and r.key=p_role_key and p.account_status='approved') $$;
create or replace function public.is_department_officer(p_department_id uuid,p_role_key text default null)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select exists(select 1 from public.department_officer_assignments a join public.roles r on r.id=a.officer_role_id
 join public.profiles p on p.id=a.user_id where a.user_id=auth.uid() and a.department_id=p_department_id
 and a.is_active and (a.starts_on is null or a.starts_on<=current_date)
 and (a.ends_on is null or a.ends_on>=current_date) and p.account_status='approved'
 and (p_role_key is null or r.key=p_role_key)) $$;
create or replace function public.can_access_department(p_department_id uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select public.has_role('admin') or public.is_department_officer(p_department_id) or exists(
 select 1 from public.profiles p where p.id=auth.uid() and p.department_id=p_department_id and p.account_status='approved') $$;
create or replace function public.can_view_profile(p_profile_id uuid)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 select p_profile_id=auth.uid() or public.has_role('admin') or exists(select 1 from public.profiles p
 where p.id=p_profile_id and public.is_department_officer(p.department_id)) $$;

alter table public.institutions enable row level security;
alter table public.departments enable row level security;
alter table public.roles enable row level security;
alter table public.profiles enable row level security;
alter table public.user_role_assignments enable row level security;
alter table public.department_officer_assignments enable row level security;

create policy institutions_read on public.institutions for select to authenticated using(is_active or public.has_role('admin'));
create policy institutions_admin on public.institutions for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));
create policy departments_read on public.departments for select to authenticated using(is_active or public.has_role('admin'));
create policy departments_admin on public.departments for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));
create policy roles_read on public.roles for select to authenticated using(true);
create policy roles_admin on public.roles for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));
create policy profiles_read on public.profiles for select to authenticated using(public.can_view_profile(id));
create policy profiles_self_update on public.profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
create policy profiles_admin on public.profiles for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));
create policy role_assignments_read on public.user_role_assignments for select to authenticated using(user_id=auth.uid() or public.has_role('admin'));
create policy role_assignments_admin on public.user_role_assignments for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));
create policy officer_assignments_read on public.department_officer_assignments for select to authenticated using(user_id=auth.uid() or public.has_role('admin'));
create policy officer_assignments_admin on public.department_officer_assignments for all to authenticated using(public.has_role('admin')) with check(public.has_role('admin'));

revoke all on public.institutions,public.departments,public.roles,public.profiles,public.user_role_assignments,public.department_officer_assignments from anon;
grant select on public.institutions,public.departments,public.roles,public.profiles,public.user_role_assignments,public.department_officer_assignments to authenticated;
grant update(full_name,personal_email,designation,cadre,employee_id,gender,date_of_birth,joining_date,
 experience_in_institution,experience_outside_institution,industry_experience,qualifications,specializations,
 certifications,avatar_storage_path) on public.profiles to authenticated;
grant insert,update,delete on public.institutions,public.departments,public.roles,public.user_role_assignments,public.department_officer_assignments to authenticated;
comment on table public.profiles is 'One profile per authenticated account. Public registration always creates pending Faculty.';
comment on table public.department_officer_assignments is 'Department-scoped Reporting Officer/HoD and Reviewing Officer assignments managed by Admin.';
