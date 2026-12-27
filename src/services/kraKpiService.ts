import { getSupabaseClient } from '../lib/supabase';
import type {
  AppraisalCycleRecord,
  AppraisalTemplateRecord,
  KraKpiFormRecord,
  KraKpiItemRecord,
  KraKpiReviewRecord,
} from '../types/database';

export async function listAppraisalCycles(
  institutionId: string
): Promise<AppraisalCycleRecord[]> {
  const { data, error } = await getSupabaseClient()
    .from('appraisal_cycles')
    .select('*')
    .eq('institution_id', institutionId)
    .order('starts_on', { ascending: false });

  if (error) throw error;
  return (data ?? []) as AppraisalCycleRecord[];
}

export async function getActiveAppraisalCycle(
  institutionId: string
): Promise<AppraisalCycleRecord | null> {
  const { data, error } = await getSupabaseClient()
    .from('appraisal_cycles')
    .select('*')
    .eq('institution_id', institutionId)
    .eq('is_active', true)
    .maybeSingle();

  if (error) throw error;
  return (data as AppraisalCycleRecord | null) ?? null;
}

export async function getFacultyTemplate(
  cycleId: string
): Promise<AppraisalTemplateRecord | null> {
  const supabase = getSupabaseClient();
  const { data: facultyRole, error: roleError } = await supabase
    .from('roles')
    .select('id')
    .eq('key', 'faculty')
    .single();
  if (roleError) throw roleError;

  const { data, error } = await supabase
    .from('appraisal_templates')
    .select('*')
    .eq('cycle_id', cycleId)
    .eq('target_role_id', facultyRole.id)
    .eq('is_published', true)
    .order('version', { ascending: false })
    .limit(1)
    .maybeSingle();

  if (error) throw error;
  return (data as AppraisalTemplateRecord | null) ?? null;
}

export async function getOrCreateFacultyKraKpiForm(
  cycleId: string,
  templateId: string,
  departmentId: string
): Promise<KraKpiFormRecord> {
  const supabase = getSupabaseClient();
  const { data: userData, error: userError } = await supabase.auth.getUser();
  if (userError) throw userError;
  if (!userData.user) throw new Error('Sign in to open the KRA/KPI form.');

  const { data: existing, error: existingError } = await supabase
    .from('kra_kpi_forms')
    .select('*')
    .eq('faculty_user_id', userData.user.id)
    .eq('cycle_id', cycleId)
    .maybeSingle();

  if (existingError) throw existingError;
  if (existing) return existing as KraKpiFormRecord;

  const { data, error } = await supabase
    .from('kra_kpi_forms')
    .insert({
      faculty_user_id: userData.user.id,
      department_id: departmentId,
      cycle_id: cycleId,
      template_id: templateId,
    })
    .select('*')
    .single();

  if (error) throw error;
  return data as KraKpiFormRecord;
}

export async function listKraKpiItems(
  formId: string
): Promise<KraKpiItemRecord[]> {
  const { data, error } = await getSupabaseClient()
    .from('kra_kpi_items')
    .select('*')
    .eq('form_id', formId)
    .order('display_order');

  if (error) throw error;
  return (data ?? []) as KraKpiItemRecord[];
}

export async function saveKraKpiItems(
  formId: string,
  items: KraKpiItemRecord[]
): Promise<KraKpiItemRecord[]> {
  if (items.some((item) => !/^[1-5][a-z]$/.test(item.item_key))) {
    throw new Error('KRA/KPI item keys must match the existing 1a–5g item identifiers.');
  }

  const payload = items.map((item, index) => ({
    form_id: formId,
    item_key: item.item_key,
    serial_number: item.serial_number,
    category_name: item.category_name,
    category_number: item.category_number,
    kra_description: item.kra_description,
    planned_semester_1: item.planned_semester_1 ?? null,
    planned_semester_2: item.planned_semester_2 ?? null,
    faculty_remarks: item.faculty_remarks ?? null,
    display_order: item.display_order ?? index,
  }));

  if (payload.length === 0) return [];

  const { data, error } = await getSupabaseClient()
    .from('kra_kpi_items')
    .upsert(payload, { onConflict: 'form_id,item_key' })
    .select('*')
    .order('display_order');

  if (error) throw error;
  return (data ?? []) as KraKpiItemRecord[];
}

export async function listKraKpiReviews(
  itemIds: string[]
): Promise<KraKpiReviewRecord[]> {
  if (itemIds.length === 0) return [];
  const { data, error } = await getSupabaseClient()
    .from('kra_kpi_reviews')
    .select('*')
    .in('item_id', itemIds)
    .order('review_period');

  if (error) throw error;
  return (data ?? []) as KraKpiReviewRecord[];
}

export async function saveKraKpiReview(
  review: Omit<KraKpiReviewRecord, 'id' | 'created_at' | 'updated_at'>
): Promise<KraKpiReviewRecord> {
  const { data, error } = await getSupabaseClient()
    .from('kra_kpi_reviews')
    .upsert(review, {
      onConflict: 'item_id,reviewer_user_id,review_period',
    })
    .select('*')
    .single();

  if (error) throw error;
  return data as KraKpiReviewRecord;
}

export async function submitKraKpiForm(
  formId: string
): Promise<KraKpiFormRecord> {
  const { data, error } = await getSupabaseClient().rpc(
    'submit_kra_kpi_form',
    { p_form_id: formId }
  );

  if (error) throw error;
  return data as KraKpiFormRecord;
}

export async function getFacultyKraKpiFormForFaculty(
  facultyUserId: string,
  cycleId: string
): Promise<KraKpiFormRecord | null> {
  const { data, error } = await getSupabaseClient()
    .from('kra_kpi_forms')
    .select('*')
    .eq('faculty_user_id', facultyUserId)
    .eq('cycle_id', cycleId)
    .maybeSingle();

  if (error) throw error;
  return (data as KraKpiFormRecord | null) ?? null;
}

export async function saveKraKpiFormMetadata(
  formId: string,
  formMetadata: Record<string, unknown>
): Promise<KraKpiFormRecord> {
  const { data, error } = await getSupabaseClient()
    .from('kra_kpi_forms')
    .update({ form_metadata: formMetadata })
    .eq('id', formId)
    .eq('status', 'draft')
    .select('*')
    .single();

  if (error) throw error;
  return data as KraKpiFormRecord;
}

export async function addKraKpiSignoff(
  formId: string,
  signoffRole: 'faculty' | 'reporting_officer',
  declarationText?: string | null
) {
  const { data: authData, error: authError } =
    await getSupabaseClient().auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in to record a KRA/KPI sign-off.');

  const supabase = getSupabaseClient();
  const { data: existing, error: existingError } = await supabase
    .from('kra_kpi_signoffs')
    .select('*')
    .eq('form_id', formId)
    .eq('signoff_role', signoffRole)
    .maybeSingle();
  if (existingError) throw existingError;
  if (existing) return existing;

  const { data, error } = await supabase
    .from('kra_kpi_signoffs')
    .insert({
      form_id: formId,
      signoff_role: signoffRole,
      signer_user_id: authData.user.id,
      declaration_text: declarationText ?? null,
    })
    .select('*')
    .single();

  if (error) throw error;
  return data;
}
