import { getSupabaseClient } from '../lib/supabase';
import type {
  DepartmentRecord,
  InstitutionRecord,
  ProfileRecord,
} from '../types/database';

export interface ProfileUpdateInput {
  full_name?: string;
  personal_email?: string | null;
  designation?: string | null;
  cadre?: string | null;
  employee_id?: string | null;
  gender?: string | null;
  date_of_birth?: string | null;
  joining_date?: string | null;
  experience_in_institution?: number | null;
  experience_outside_institution?: number | null;
  industry_experience?: number | null;
  qualifications?: string | null;
  specializations?: string | null;
  certifications?: string | null;
  avatar_storage_path?: string | null;
}

export async function listActiveInstitutions(): Promise<InstitutionRecord[]> {
  const { data, error } = await getSupabaseClient()
    .from('institutions')
    .select('id,name,code,is_active')
    .eq('is_active', true)
    .order('name');

  if (error) throw error;
  return (data ?? []) as InstitutionRecord[];
}

export async function listActiveDepartments(
  institutionId?: string
): Promise<DepartmentRecord[]> {
  let query = getSupabaseClient()
    .from('departments')
    .select('id,institution_id,name,code,is_active')
    .eq('is_active', true)
    .order('name');

  if (institutionId) query = query.eq('institution_id', institutionId);
  const { data, error } = await query;
  if (error) throw error;
  return (data ?? []) as DepartmentRecord[];
}

export async function getMyProfile(): Promise<ProfileRecord> {
  const user = await getSupabaseClient().auth.getUser();
  if (user.error) throw user.error;
  if (!user.data.user) throw new Error('Sign in to view the Faculty profile.');

  const { data, error } = await getSupabaseClient()
    .from('profiles')
    .select(
      '*, departments(name,code), institutions(name,code), user_role_assignments(roles(key,display_name))'
    )
    .eq('id', user.data.user.id)
    .single();

  if (error) throw error;
  return data as unknown as ProfileRecord;
}

export async function getProfileById(userId: string): Promise<ProfileRecord> {
  const { data, error } = await getSupabaseClient()
    .from('profiles')
    .select(
      '*, departments(name,code), institutions(name,code), user_role_assignments(roles(key,display_name))'
    )
    .eq('id', userId)
    .single();

  if (error) throw error;
  return data as unknown as ProfileRecord;
}

export async function updateMyProfile(
  updates: ProfileUpdateInput
): Promise<ProfileRecord> {
  const { data: authData, error: authError } =
    await getSupabaseClient().auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in to update the profile.');

  const { data, error } = await getSupabaseClient()
    .from('profiles')
    .update(updates)
    .eq('id', authData.user.id)
    .select('*')
    .single();

  if (error) throw error;
  return data as ProfileRecord;
}

export async function reviewRegistration(
  requestId: string,
  decision: 'approved' | 'rejected',
  reviewerNote?: string
) {
  const { data, error } = await getSupabaseClient().rpc(
    'admin_review_registration',
    {
      p_request_id: requestId,
      p_decision: decision,
      p_reviewer_note: reviewerNote ?? null,
    }
  );

  if (error) throw error;
  return data;
}

export async function assignUserRole(
  userId: string,
  roleKey: 'faculty' | 'reporting_officer' | 'reviewing_officer' | 'admin'
) {
  const supabase = getSupabaseClient();
  const { data: role, error: roleError } = await supabase
    .from('roles')
    .select('id')
    .eq('key', roleKey)
    .single();
  if (roleError) throw roleError;

  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Admin authentication is required.');

  if (roleKey !== 'faculty') {
    const { error: removeFacultyError } = await supabase
      .from('user_role_assignments')
      .delete()
      .eq('user_id', userId)
      .eq(
        'role_id',
        (
          await supabase.from('roles').select('id').eq('key', 'faculty').single()
        ).data?.id ?? ''
      );
    if (removeFacultyError) throw removeFacultyError;
  }

  const { error } = await supabase.from('user_role_assignments').upsert(
    {
      user_id: userId,
      role_id: role.id,
      assigned_by: authData.user.id,
    },
    { onConflict: 'user_id,role_id' }
  );
  if (error) throw error;
}

export async function assignDepartmentOfficer(
  userId: string,
  departmentId: string,
  roleKey: 'reporting_officer' | 'reviewing_officer',
  startsOn?: string | null,
  endsOn?: string | null
) {
  const supabase = getSupabaseClient();
  const { data: role, error: roleError } = await supabase
    .from('roles')
    .select('id')
    .eq('key', roleKey)
    .single();
  if (roleError) throw roleError;

  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Admin authentication is required.');

  // The matching role assignment is a prerequisite enforced by the database trigger.
  const { error } = await supabase.from('department_officer_assignments').upsert(
    {
      user_id: userId,
      department_id: departmentId,
      officer_role_id: role.id,
      assigned_by: authData.user.id,
      starts_on: startsOn ?? null,
      ends_on: endsOn ?? null,
      is_active: true,
    },
    { onConflict: 'department_id,user_id,officer_role_id' }
  );
  if (error) throw error;
}
