export type AccountStatus =
  | 'pending_admin_approval'
  | 'approved'
  | 'rejected';

export type AppraisalStatus =
  | 'draft'
  | 'submitted'
  | 'changes_requested'
  | 'resubmitted'
  | 'locked';

export type AppRole =
  | 'faculty'
  | 'reporting_officer'
  | 'reviewing_officer'
  | 'admin';

export type FacultyCadre = 'P' | 'AssoP' | 'AP' | 'Sr Lec' | 'Lec';

export interface DepartmentRecord {
  id: string;
  institution_id: string;
  name: string;
  code: string;
  is_active: boolean;
}

export interface InstitutionRecord {
  id: string;
  name: string;
  code: string;
  is_active: boolean;
}

export interface ProfileRecord {
  id: string;
  institution_id: string | null;
  department_id: string | null;
  full_name: string;
  official_email: string;
  personal_email: string | null;
  designation: string | null;
  cadre: FacultyCadre | null;
  employee_id: string | null;
  gender: string | null;
  date_of_birth: string | null;
  joining_date: string | null;
  experience_in_institution: number | null;
  experience_outside_institution: number | null;
  industry_experience: number | null;
  qualifications: string | null;
  specializations: string | null;
  certifications: string | null;
  avatar_storage_path: string | null;
  account_status: AccountStatus;
  created_at: string;
  updated_at: string;
  departments?: { name: string; code: string } | null;
  institutions?: { name: string; code: string } | null;
  user_role_assignments?: Array<{
    roles: { key: AppRole; display_name: string } | null;
  }>;
}

export interface RegistrationRequestRecord {
  id: string;
  user_id: string;
  requested_role: 'faculty';
  decision_status: AccountStatus;
  submitted_profile: Record<string, unknown>;
  reviewed_by: string | null;
  reviewed_at: string | null;
  reviewer_note: string | null;
  created_at: string;
}

export interface AppraisalCycleRecord {
  id: string;
  institution_id: string;
  academic_year: string;
  starts_on: string | null;
  ends_on: string | null;
  kra_kpi_deadline: string | null;
  appraisal_deadline: string | null;
  evidence_deadline: string | null;
  is_active: boolean;
}

export interface AppraisalTemplateRecord {
  id: string;
  cycle_id: string;
  target_role_id: string;
  template_key: string;
  version: number;
  schema_version: number;
  template_definition: Record<string, unknown>;
  is_published: boolean;
}

export interface KraKpiFormRecord {
  id: string;
  faculty_user_id: string;
  department_id: string;
  cycle_id: string;
  template_id: string;
  form_metadata?: Record<string, unknown>;
  status: 'draft' | 'submitted';
  submitted_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface KraKpiItemRecord {
  id?: string;
  form_id: string;
  item_key: string;
  serial_number: string;
  category_name: string;
  category_number: number;
  kra_description: string;
  planned_semester_1?: string | null;
  planned_semester_2?: string | null;
  faculty_remarks?: string | null;
  display_order: number;
}

export interface KraKpiReviewRecord {
  id: string;
  item_id: string;
  reviewer_user_id: string;
  review_period: 'semester_1' | 'semester_2';
  review_value: string | null;
  comments: string | null;
  created_at: string;
  updated_at: string;
}

export interface AppraisalRecord {
  id: string;
  faculty_user_id: string;
  department_id: string;
  cycle_id: string;
  template_id: string;
  status: AppraisalStatus;
  submitted_at: string | null;
  resubmitted_at: string | null;
  locked_at: string | null;
  created_at: string;
  updated_at: string;
}

export interface AppraisalSectionRecord {
  id?: string;
  appraisal_id: string;
  section_key: 'I' | 'II' | 'III' | 'IV' | 'V' | 'VI';
  schema_version: number;
  section_data: Record<string, unknown>;
  updated_by?: string | null;
}

export interface AppraisalActivityRecord {
  id?: string;
  appraisal_id: string;
  section_key: string;
  table_ref: string;
  activity_key?: string | null;
  activity_label: string;
  details: Record<string, unknown>;
  max_marks: number | null;
  claimed_marks: number;
  assessed_marks?: number | null;
  display_order: number;
}

export interface AppraisalScoreRecord {
  id?: string;
  appraisal_id: string;
  section_key: 'IV' | 'V' | 'VI';
  criterion_code: 'A' | 'B' | 'C' | 'D' | 'E' | 'F' | 'G';
  criterion_name: string;
  max_score: number;
  claimed_score: number;
  assessed_score?: number | null;
  display_order: number;
}

export interface EvidenceFileRecord {
  id: string;
  faculty_user_id: string;
  department_id: string;
  appraisal_id: string;
  category_id: string | null;
  file_name: string;
  storage_path: string | null;
  content_type: string | null;
  byte_size: number | null;
  description: string | null;
  external_url: string | null;
  verification_status: 'pending' | 'verified' | 'rejected';
  uploaded_by: string;
  uploaded_at: string;
  updated_at: string;
}

export interface DepartmentDashboardRecord {
  department_id: string;
  department_name: string;
  faculty_user_id: string;
  faculty_name: string;
  designation: string | null;
  cadre: FacultyCadre | null;
  cycle_id: string;
  academic_year: string;
  kra_kpi_deadline: string | null;
  appraisal_deadline: string | null;
  evidence_deadline: string | null;
  kra_kpi_form_id: string | null;
  planned_kpi_items: number;
  appraisal_id: string | null;
  appraisal_status: AppraisalStatus | 'not_started';
  claimed_score_total: number;
  assessed_score_total: number;
  evidence_total: number;
  evidence_verified: number;
  evidence_pending: number;
  evidence_rejected: number;
  last_activity_at: string | null;
}

export interface RegisterFacultyInput {
  fullName: string;
  officialEmail: string;
  password: string;
  departmentId?: string | null;
  personalEmail?: string | null;
  designation?: string | null;
  cadre?: FacultyCadre | null;
  employeeId?: string | null;
  gender?: string | null;
  dateOfBirth?: string | null;
  joiningDate?: string | null;
  experienceInInstitution?: number | null;
  experienceOutsideInstitution?: number | null;
  industryExperience?: number | null;
  qualifications?: string | null;
  specializations?: string | null;
}
