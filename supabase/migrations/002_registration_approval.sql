-- Phase 1 continued: every public sign-up is Faculty + pending approval.
create table public.registration_requests (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null unique references public.profiles(id) on delete cascade,
 requested_role text not null default 'faculty' check(requested_role='faculty'),
 decision_status text not null default 'pending_admin_approval'
   check(decision_status in ('pending_admin_approval','approved','rejected')),
 submitted_profile jsonb not null default '{}'::jsonb,
 reviewed_by uuid references public.profiles(id),
 reviewed_at timestamptz,
 reviewer_note text,
 created_at timestamptz not null default now(),
 check((decision_status='pending_admin_approval' and reviewed_at is null)
    or (decision_status<>'pending_admin_approval' and reviewed_at is not null))
);

create or replace function public.handle_new_auth_user()
returns trigger language plpgsql security definer set search_path=public,auth,pg_temp as $$
declare
 v_department_id uuid;
 v_institution_id uuid;
 v_name text;
 v_role_id uuid;
begin
 v_department_id := nullif(new.raw_user_meta_data->>'department_id','')::uuid;
 if v_department_id is not null then
   select institution_id into v_institution_id from public.departments where id=v_department_id and is_active;
 end if;
 v_name := coalesce(nullif(trim(new.raw_user_meta_data->>'full_name'),''), split_part(coalesce(new.email,''),'@',1));
 insert into public.profiles(id,institution_id,department_id,full_name,official_email,personal_email,designation,cadre,
   gender,date_of_birth,joining_date,experience_in_institution,experience_outside_institution,industry_experience,
   qualifications,specializations,account_status)
 values(new.id,v_institution_id,v_department_id,v_name,coalesce(new.email,new.raw_user_meta_data->>'official_email'),
   nullif(new.raw_user_meta_data->>'personal_email',''),nullif(new.raw_user_meta_data->>'designation',''),
   nullif(new.raw_user_meta_data->>'cadre',''),nullif(new.raw_user_meta_data->>'gender',''),
   nullif(new.raw_user_meta_data->>'date_of_birth','')::date,nullif(new.raw_user_meta_data->>'joining_date','')::date,
   nullif(new.raw_user_meta_data->>'experience_in_institution','')::numeric,
   nullif(new.raw_user_meta_data->>'experience_outside_institution','')::numeric,
   nullif(new.raw_user_meta_data->>'industry_experience','')::numeric,
   nullif(new.raw_user_meta_data->>'qualifications',''),nullif(new.raw_user_meta_data->>'specializations',''),
   'pending_admin_approval');
 select id into v_role_id from public.roles where key='faculty';
 insert into public.user_role_assignments(user_id,role_id) values(new.id,v_role_id);
 insert into public.registration_requests(user_id,submitted_profile)
 values(new.id,coalesce(new.raw_user_meta_data,'{}'::jsonb));
 return new;
end;
$$;

drop trigger if exists on_auth_user_created_faculty_profile on auth.users;
create trigger on_auth_user_created_faculty_profile after insert on auth.users
for each row execute function public.handle_new_auth_user();

create or replace function public.admin_review_registration(
 p_request_id uuid,p_decision text,p_reviewer_note text default null
) returns public.registration_requests
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_request public.registration_requests;
begin
 if not public.has_role('admin') then raise exception 'Admin access required'; end if;
 if p_decision not in ('approved','rejected') then raise exception 'Decision must be approved or rejected'; end if;
 select * into v_request from public.registration_requests where id=p_request_id for update;
 if not found then raise exception 'Registration request not found'; end if;
 if v_request.decision_status<>'pending_admin_approval' then raise exception 'Registration request already reviewed'; end if;
 update public.profiles set account_status=case when p_decision='approved' then 'approved'::public.account_status else 'rejected'::public.account_status end
 where id=v_request.user_id;
 update public.registration_requests set decision_status=p_decision,reviewed_by=auth.uid(),reviewed_at=now(),
   reviewer_note=p_reviewer_note where id=p_request_id returning * into v_request;
 return v_request;
end;
$$;

alter table public.registration_requests enable row level security;
create policy registration_read_own_or_admin on public.registration_requests
 for select to authenticated using(user_id=auth.uid() or public.has_role('admin'));
revoke all on public.registration_requests from anon,authenticated;
grant select on public.registration_requests to authenticated;
revoke all on function public.admin_review_registration(uuid,text,text) from public,anon;
grant execute on function public.admin_review_registration(uuid,text,text) to authenticated;

comment on function public.admin_review_registration(uuid,text,text) is
 'Admin-only registration decision. Approval enables the existing Faculty role; it does not grant an officer role.';
