-- Idempotent development seed: institution, initial department and evidence categories.
-- No user accounts, passwords or sample appraisals are seeded.
do $$
declare
  v_institution_id uuid;
begin
  insert into public.institutions(name, code, is_active)
  values ('Dr. D. Y. Patil College of Engineering, Akurdi', 'DYP-COE-AKURDI', true)
  on conflict (code) do update set name = excluded.name, is_active = true
  returning id into v_institution_id;

  insert into public.departments(institution_id, name, code, is_active)
  values (v_institution_id, 'Artificial Intelligence and Data Science', 'AI-DS', true)
  on conflict (institution_id, code) do update set name = excluded.name, is_active = true;

  insert into public.evidence_categories(institution_id, name)
  values
    (v_institution_id, 'Publication'),
    (v_institution_id, 'Teaching'),
    (v_institution_id, 'Patent / IPR'),
    (v_institution_id, 'MoU / Linkage'),
    (v_institution_id, 'FDP / STTP'),
    (v_institution_id, 'Conference'),
    (v_institution_id, 'Consultancy'),
    (v_institution_id, 'Project'),
    (v_institution_id, 'Awards & Honors'),
    (v_institution_id, 'Student Welfare'),
    (v_institution_id, 'Official Order')
  on conflict (institution_id, name) do update set is_active = true;
end $$;
