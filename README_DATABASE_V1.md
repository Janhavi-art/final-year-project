# Version 1 database setup

This branch adds the Supabase database foundation for the **Faculty-side Version 1 scope** in the Core Database Technical Plan.

## Included

- Institution and department identity (seeded with the AI&DS department).
- Faculty, Reporting Officer, Reviewing Officer and Admin roles.
- Self-registration as Faculty with `pending_admin_approval`, followed by Admin review.
- Department-scoped officer assignments.
- Appraisal cycles and versioned role templates.
- One Faculty KRA/KPI plan per cycle, preserving the existing `1a–5g` UI item keys.
- Faculty appraisal Sections I–VI, relational activity rows and A–G score items.
- Faculty claims separated from HoD assessments.
- Private evidence storage, evidence links, verification history and targeted correction requests.
- Appraisal status history and the V1 status flow: `draft → submitted → changes_requested → resubmitted → locked`.
- Derived department dashboard views; no duplicated dashboard values are stored.
- RLS policies and SQL tests for Faculty, HoD, Reviewing Officer and Admin access.

## 1. Install dependencies and connect Supabase

From the repository root, install the new Supabase client dependency and refresh the Bun lockfile:

\`\`\`bash
bun install
\`\`\`

Install the Supabase CLI, then from the repository root:

```bash
supabase login
supabase link --project-ref YOUR_PROJECT_REF
```

Create a local `.env.local` from `.env.example` and fill in:

```env
VITE_SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_SUPABASE_PUBLISHABLE_KEY
```

Only the publishable/anon key belongs in the browser. The backend's existing VITE_SUPABASE_PUBLISHABLE_KEY name is retained. **Never place the service-role key in `VITE_*` variables or commit it.**

## 2. Apply schema and seed

For a linked development project:

```bash
supabase db push
```

For a local Supabase stack, `supabase db reset` applies all migrations and the configured AI&DS development seed. The seed creates the institution, department and standard evidence categories only. It does not create users, an Admin login, sample Faculty appraisals or an academic cycle.

Run the SQL tests with:

```bash
supabase test db
```

## 3. Bootstrap the first Admin

The first Admin must be provisioned out-of-band once, because public self-registration must never grant Admin permissions. Create the intended Admin identity in Supabase Auth, then run this once in the Supabase SQL Editor, replacing the email with the institution-controlled Admin address:

```sql
begin;

update public.profiles
set account_status = 'approved'
where lower(official_email) = lower('admin@example.edu');

delete from public.user_role_assignments ura
using public.roles r, public.profiles p
where ura.role_id = r.id
  and ura.user_id = p.id
  and lower(p.official_email) = lower('admin@example.edu')
  and r.key = 'faculty';

insert into public.user_role_assignments (user_id, role_id)
select p.id, r.id
from public.profiles p
join public.roles r on r.key = 'admin'
where lower(p.official_email) = lower('admin@example.edu')
on conflict (user_id, role_id) do nothing;

commit;
```

After the first Admin signs in, they can approve Faculty registrations, assign officer roles and department access, configure cycles, and publish templates. A Reporting Officer/HoD must have both the role assignment and the department assignment. A Reviewing Officer receives department read access only.

## 4. Configure a cycle and template

No cycle dates or official rubric have been invented. After the guide confirms the dates and authoritative Section I–VI/rubric document, the Admin should create the academic cycle and publish a Faculty template for that cycle. Templates are versioned; the Faculty form tables reject non-Faculty templates in Version 1.

The existing KRA/KPI item definitions are retained in the UI code. Persist each item using its existing key (`1a` through `5g`). Section-specific fields for appraisal Sections I–VI belong in `appraisal_section_data.section_data` with the corresponding template schema version. Common activities, marks, scores and evidence links remain relational.

## 5. Security and workflow notes

- Pending users can read only their own profile and registration status. They cannot open Faculty features.
- Approved Faculty can create and edit their own draft forms and evidence. Submission locks the normal draft-edit path.
- HoD/Reporting Officer access is limited to assigned departments. They can verify/reject evidence, request a correction for a specific evidence item, assess marks in the separate assessed fields, and lock a resubmitted appraisal.
- Reviewing Officers have read-only department access. No personal Reviewing Officer form, mark editing, or institutional approval stage is included.
- Admin operations are protected by RLS and Admin-only policies/RPC checks.
- Evidence uploads use the private `faculty-evidence` Storage bucket. The application must use short-lived signed URLs for downloads.
- Dashboard views use `security_invoker` so caller permissions and source-table RLS remain in force.

## Current integration boundary

The Supabase client, typed database contracts, migrations, and domain service modules are present. Supabase Auth is connected to the Login and Registration screens, including the pending-approval gate. The existing Faculty KRA/KPI screen is connected to cycle/template loading, draft persistence, Faculty submission, and HoD review/sign-off.

The Faculty appraisal Sections I–VI screen, Evidence screen, Profile screen, and Department dashboard screen have **not yet been fully migrated from their existing mock/local UI handlers to the new services**. The service modules cover their intended database operations, but their UI flows still require integration and validation. Do not treat hard-coded legacy profile particulars, mock appraisal marks, sample evidence, or dashboard values as production records. The app is not ready for production use until those screens are migrated, the official appraisal rubric is confirmed, migrations are applied to the target Supabase project, and the RLS tests are run against that project.

## Explicitly deferred

No officer-owned appraisal forms, final Principal/HoI/Academic Council approvals, attendance/ERP integration, notification delivery, cross-college analytics or PDF archival policy are included in this implementation.
