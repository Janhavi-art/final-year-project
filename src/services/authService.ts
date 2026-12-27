import { getSupabaseClient } from '../lib/supabase';
import type {
  AccountStatus,
  ProfileRecord,
  RegisterFacultyInput,
  RegistrationRequestRecord,
} from '../types/database';

export interface SignInResult {
  profile: ProfileRecord;
  status: AccountStatus;
  registrationRequest: RegistrationRequestRecord | null;
}

export async function registerFaculty(input: RegisterFacultyInput) {
  const supabase = getSupabaseClient();
  const { data, error } = await supabase.auth.signUp({
    email: input.officialEmail.trim().toLowerCase(),
    password: input.password,
    options: {
      data: {
        full_name: input.fullName.trim(),
        official_email: input.officialEmail.trim().toLowerCase(),
        personal_email: input.personalEmail?.trim() || null,
        department_id: input.departmentId || null,
        designation: input.designation || null,
        cadre: input.cadre || null,
        employee_id: input.employeeId || null,
        gender: input.gender || null,
        date_of_birth: input.dateOfBirth || null,
        joining_date: input.joiningDate || null,
        experience_in_institution: input.experienceInInstitution ?? null,
        experience_outside_institution: input.experienceOutsideInstitution ?? null,
        industry_experience: input.industryExperience ?? null,
        qualifications: input.qualifications || null,
        specializations: input.specializations || null,
      },
    },
  });

  if (error) throw error;

  // Registration must not become a Faculty session before Admin approval.
  if (data.session) {
    const { error: signOutError } = await supabase.auth.signOut();
    if (signOutError) throw signOutError;
  }

  return {
    userId: data.user?.id ?? null,
    confirmationRequired: !data.session,
    accountStatus: 'pending_admin_approval' as const,
  };
}

export async function signInWithPassword(
  email: string,
  password: string
): Promise<SignInResult> {
  const supabase = getSupabaseClient();
  const { data: authData, error: authError } =
    await supabase.auth.signInWithPassword({
      email: email.trim().toLowerCase(),
      password,
    });

  if (authError) throw authError;
  if (!authData.user) throw new Error('Authentication did not return a user.');

  const { data: profile, error: profileError } = await supabase
    .from('profiles')
    .select(
      '*, departments(name,code), institutions(name,code), user_role_assignments(roles(key,display_name))'
    )
    .eq('id', authData.user.id)
    .single();

  if (profileError) throw profileError;

  const profileRecord = profile as unknown as ProfileRecord;
  const { data: request, error: requestError } = await supabase
    .from('registration_requests')
    .select('*')
    .eq('user_id', authData.user.id)
    .maybeSingle();

  if (requestError) throw requestError;

  if (profileRecord.account_status !== 'approved') {
    const { error: signOutError } = await getSupabaseClient().auth.signOut();
    if (signOutError) throw signOutError;
  }

  return {
    profile: profileRecord,
    status: profileRecord.account_status,
    registrationRequest: (request as RegistrationRequestRecord | null) ?? null,
  };
}

export async function signOut() {
  const { error } = await getSupabaseClient().auth.signOut();
  if (error) throw error;
}

export async function getCurrentAuthUser() {
  const { data, error } = await getSupabaseClient().auth.getUser();
  if (error) throw error;
  return data.user;
}

export function onAuthStateChange(
  callback: (event: string, sessionUserId: string | null) => void
) {
  const { data } = getSupabaseClient().auth.onAuthStateChange((event, session) => {
    callback(event, session?.user.id ?? null);
  });
  return data.subscription;
}
