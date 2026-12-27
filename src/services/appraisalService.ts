import { getSupabaseClient } from '../lib/supabase';
import type {
  AppraisalActivityRecord,
  AppraisalRecord,
  AppraisalScoreRecord,
  AppraisalSectionRecord,
  AppraisalTemplateRecord,
  AppraisalStatus,
} from '../types/database';

export interface AppraisalBundle {
  appraisal: AppraisalRecord;
  sections: AppraisalSectionRecord[];
  activities: AppraisalActivityRecord[];
  scores: AppraisalScoreRecord[];
  statusHistory: Array<Record<string, unknown>>;
  signoffs: Array<Record<string, unknown>>;
}

export async function getOrCreateFacultyAppraisal(
  cycleId: string,
  template: AppraisalTemplateRecord,
  departmentId: string
): Promise<AppraisalRecord> {
  const supabase = getSupabaseClient();
  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in to open the appraisal form.');

  const { data: existing, error: existingError } = await supabase
    .from('appraisals')
    .select('*')
    .eq('faculty_user_id', authData.user.id)
    .eq('cycle_id', cycleId)
    .maybeSingle();

  if (existingError) throw existingError;
  if (existing) return existing as AppraisalRecord;

  const { data, error } = await supabase
    .from('appraisals')
    .insert({
      faculty_user_id: authData.user.id,
      department_id: departmentId,
      cycle_id: cycleId,
      template_id: template.id,
    })
    .select('*')
    .single();

  if (error) throw error;
  return data as AppraisalRecord;
}

export async function loadAppraisalBundle(
  appraisalId: string
): Promise<AppraisalBundle> {
  const supabase = getSupabaseClient();
  const [appraisalResult, sectionResult, activityResult, scoreResult, historyResult, signoffResult] =
    await Promise.all([
      supabase.from('appraisals').select('*').eq('id', appraisalId).single(),
      supabase.from('appraisal_section_data').select('*').eq('appraisal_id', appraisalId),
      supabase.from('appraisal_activity_entries').select('*').eq('appraisal_id', appraisalId).order('display_order'),
      supabase.from('appraisal_score_items').select('*').eq('appraisal_id', appraisalId).order('display_order'),
      supabase.from('appraisal_status_history').select('*').eq('appraisal_id', appraisalId).order('changed_at'),
      supabase.from('appraisal_signoffs').select('*').eq('appraisal_id', appraisalId).order('signed_at'),
    ]);

  const error =
    appraisalResult.error ??
    sectionResult.error ??
    activityResult.error ??
    scoreResult.error ??
    historyResult.error ??
    signoffResult.error;
  if (error) throw error;
  if (!appraisalResult.data) throw new Error('Appraisal record was not found.');

  return {
    appraisal: appraisalResult.data as AppraisalRecord,
    sections: (sectionResult.data ?? []) as AppraisalSectionRecord[],
    activities: (activityResult.data ?? []) as AppraisalActivityRecord[],
    scores: (scoreResult.data ?? []) as AppraisalScoreRecord[],
    statusHistory: (historyResult.data ?? []) as Array<Record<string, unknown>>,
    signoffs: (signoffResult.data ?? []) as Array<Record<string, unknown>>,
  };
}

export async function saveAppraisalSection(
  section: AppraisalSectionRecord
): Promise<AppraisalSectionRecord> {
  const { data: userData, error: userError } =
    await getSupabaseClient().auth.getUser();
  if (userError) throw userError;
  if (!userData.user) throw new Error('Sign in to save appraisal data.');

  const { data, error } = await getSupabaseClient()
    .from('appraisal_section_data')
    .upsert(
      {
        appraisal_id: section.appraisal_id,
        section_key: section.section_key,
        schema_version: section.schema_version,
        section_data: section.section_data,
        updated_by: userData.user.id,
      },
      { onConflict: 'appraisal_id,section_key' }
    )
    .select('*')
    .single();

  if (error) throw error;
  return data as AppraisalSectionRecord;
}

export async function saveAppraisalActivity(
  activity: AppraisalActivityRecord
): Promise<AppraisalActivityRecord> {
  const supabase = getSupabaseClient();
  const payload = {
    appraisal_id: activity.appraisal_id,
    section_key: activity.section_key,
    table_ref: activity.table_ref,
    activity_key: activity.activity_key ?? null,
    activity_label: activity.activity_label,
    details: activity.details,
    max_marks: activity.max_marks,
    claimed_marks: activity.claimed_marks,
    assessed_marks: activity.assessed_marks ?? null,
    display_order: activity.display_order,
  };

  if (activity.id) {
    const { data, error } = await supabase
      .from('appraisal_activity_entries')
      .update(payload)
      .eq('id', activity.id)
      .eq('appraisal_id', activity.appraisal_id)
      .select('*')
      .single();
    if (error) throw error;
    return data as AppraisalActivityRecord;
  }

  const { data, error } = await supabase
    .from('appraisal_activity_entries')
    .insert(payload)
    .select('*')
    .single();
  if (error) throw error;
  return data as AppraisalActivityRecord;
}

export async function deleteAppraisalActivity(
  appraisalId: string,
  activityId: string
) {
  const { error } = await getSupabaseClient()
    .from('appraisal_activity_entries')
    .delete()
    .eq('id', activityId)
    .eq('appraisal_id', appraisalId);
  if (error) throw error;
}

export async function saveAppraisalScores(
  scores: AppraisalScoreRecord[]
): Promise<AppraisalScoreRecord[]> {
  if (scores.length === 0) return [];
  const payload = scores.map((score, index) => ({
    appraisal_id: score.appraisal_id,
    section_key: score.section_key,
    criterion_code: score.criterion_code,
    criterion_name: score.criterion_name,
    max_score: score.max_score,
    claimed_score: score.claimed_score,
    assessed_score: score.assessed_score ?? null,
    display_order: score.display_order ?? index,
  }));

  const { data, error } = await getSupabaseClient()
    .from('appraisal_score_items')
    .upsert(payload, {
      onConflict: 'appraisal_id,section_key,criterion_code',
    })
    .select('*')
    .order('display_order');

  if (error) throw error;
  return (data ?? []) as AppraisalScoreRecord[];
}

export async function submitAppraisal(
  appraisalId: string
): Promise<AppraisalRecord> {
  const { data, error } = await getSupabaseClient().rpc('submit_appraisal', {
    p_appraisal_id: appraisalId,
  });
  if (error) throw error;
  return data as AppraisalRecord;
}

export async function addFacultyDeclaration(
  appraisalId: string,
  declarationText: string
) {
  const { data: userData, error: userError } =
    await getSupabaseClient().auth.getUser();
  if (userError) throw userError;
  if (!userData.user) throw new Error('Sign in to submit the declaration.');

  const { data, error } = await getSupabaseClient()
    .from('appraisal_signoffs')
    .insert({
      appraisal_id: appraisalId,
      signoff_role: 'faculty',
      signer_user_id: userData.user.id,
      declaration_text: declarationText,
    })
    .select('*')
    .single();

  if (error) throw error;
  return data;
}

export async function requestEvidenceCorrection(
  evidenceId: string,
  reason: string
) {
  const { data, error } = await getSupabaseClient().rpc(
    'request_evidence_change',
    { p_evidence_id: evidenceId, p_request_note: reason }
  );
  if (error) throw error;
  return data;
}

export async function resubmitEvidenceCorrection(requestId: string) {
  const { data, error } = await getSupabaseClient().rpc(
    'resubmit_evidence_correction',
    { p_request_id: requestId }
  );
  if (error) throw error;
  return data;
}

export async function lockResubmittedAppraisal(
  appraisalId: string
): Promise<AppraisalRecord> {
  const { data, error } = await getSupabaseClient().rpc('lock_appraisal', {
    p_appraisal_id: appraisalId,
  });
  if (error) throw error;
  return data as AppraisalRecord;
}

export function canFacultyEditAppraisal(status: AppraisalStatus): boolean {
  return status === 'draft';
}
