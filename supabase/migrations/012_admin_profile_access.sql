-- Admins require access-field update privileges for registration decisions and administration.
-- The profile trigger rejects changes to these fields when the caller is updating their own profile
-- without an Admin role, while the RLS Admin policy authorizes administrators.
grant update (institution_id, department_id, account_status)
 on public.profiles to authenticated;

-- Complete the initial Admin bootstrap registration record when the bootstrap account exists.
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
