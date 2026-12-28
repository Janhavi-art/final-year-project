-- Preserve non-row Faculty planning fields that already exist in the KRA/KPI UI.
alter table public.kra_kpi_forms
  add column if not exists form_metadata jsonb not null default '{}'::jsonb;

comment on column public.kra_kpi_forms.form_metadata is
  'Versioned Faculty KRA/KPI form metadata such as roles/responsibilities and additional goals; 1a–5g row values remain normalized in kra_kpi_items.';
