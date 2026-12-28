-- Phase 6: dashboard views are computed from source records; no KPI/dashboard snapshots are stored.
create or replace view public.department_faculty_dashboard
with (security_invoker=true) as
select
 p.department_id,
 d.name as department_name,
 p.id as faculty_user_id,
 p.full_name as faculty_name,
 p.designation,
 p.cadre,
 c.id as cycle_id,
 c.academic_year,
 c.kra_kpi_deadline,
 c.appraisal_deadline,
 c.evidence_deadline,
 kf.id as kra_kpi_form_id,
 coalesce(kpi.planned_items,0) as planned_kpi_items,
 a.id as appraisal_id,
 coalesce(a.status::text,'not_started') as appraisal_status,
 coalesce(scores.claimed_total,0)::numeric(12,2) as claimed_score_total,
 coalesce(scores.assessed_total,0)::numeric(12,2) as assessed_score_total,
 coalesce(ev.evidence_total,0) as evidence_total,
 coalesce(ev.verified_total,0) as evidence_verified,
 coalesce(ev.pending_total,0) as evidence_pending,
 coalesce(ev.rejected_total,0) as evidence_rejected,
 greatest(kf.updated_at,a.updated_at) as last_activity_at
from public.profiles p
join public.departments d on d.id=p.department_id
join public.appraisal_cycles c on c.institution_id=p.institution_id
left join public.kra_kpi_forms kf on kf.faculty_user_id=p.id and kf.cycle_id=c.id
left join lateral (
 select count(*) filter(where nullif(trim(coalesce(i.planned_semester_1,'')),'') is not null
       or nullif(trim(coalesce(i.planned_semester_2,'')),'') is not null) as planned_items
 from public.kra_kpi_items i where i.form_id=kf.id
) kpi on true
left join public.appraisals a on a.faculty_user_id=p.id and a.cycle_id=c.id
left join lateral (
 select sum(s.claimed_score) as claimed_total,sum(s.assessed_score) as assessed_total
 from public.appraisal_score_items s where s.appraisal_id=a.id
) scores on true
left join lateral (
 select count(*) as evidence_total,
        count(*) filter(where e.verification_status='verified') as verified_total,
        count(*) filter(where e.verification_status='pending') as pending_total,
        count(*) filter(where e.verification_status='rejected') as rejected_total
 from public.evidence_files e where e.appraisal_id=a.id
) ev on true
where p.account_status='approved' and p.department_id is not null;

create or replace view public.department_kpi_performance
with (security_invoker=true) as
select
 f.department_id,
 d.name as department_name,
 f.cycle_id,
 c.academic_year,
 i.category_number,
 i.category_name,
 count(*) as defined_kpi_items,
 count(*) filter(where nullif(trim(coalesce(i.planned_semester_1,'')),'') is not null
  or nullif(trim(coalesce(i.planned_semester_2,'')),'') is not null) as planned_kpi_items,
 count(distinct f.faculty_user_id) as faculty_with_items
from public.kra_kpi_forms f
join public.departments d on d.id=f.department_id
join public.appraisal_cycles c on c.id=f.cycle_id
join public.kra_kpi_items i on i.form_id=f.id
group by f.department_id,d.name,f.cycle_id,c.academic_year,i.category_number,i.category_name;

grant select on public.department_faculty_dashboard,public.department_kpi_performance to authenticated;
comment on view public.department_faculty_dashboard is
 'Derived faculty/cycle dashboard. Uses security_invoker so source-table RLS applies to every query.';
comment on view public.department_kpi_performance is
 'Derived department KPI summary from Faculty plans. No duplicated dashboard data is persisted.';
