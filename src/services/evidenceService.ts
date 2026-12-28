import { getSupabaseClient } from '../lib/supabase';
import type { EvidenceFileRecord } from '../types/database';

const BUCKET = 'faculty-evidence';

export interface UploadEvidenceInput {
  appraisalId: string;
  departmentId: string;
  categoryId?: string | null;
  file: File;
  description?: string | null;
}

export interface ExternalEvidenceInput {
  appraisalId: string;
  departmentId: string;
  categoryId?: string | null;
  fileName: string;
  externalUrl: string;
  description?: string | null;
}

function safeFileName(fileName: string): string {
  return fileName
    .normalize('NFKC')
    .replace(/[\\/\\\\]/g, '_')
    .replace(/[^a-zA-Z0-9._ -]/g, '_')
    .slice(0, 180) || 'evidence-file';
}

async function getCurrentUserId(): Promise<string> {
  const { data, error } = await getSupabaseClient().auth.getUser();
  if (error) throw error;
  if (!data.user) throw new Error('Sign in to manage evidence.');
  return data.user.id;
}

export async function listEvidenceForAppraisal(
  appraisalId: string
): Promise<EvidenceFileRecord[]> {
  const { data, error } = await getSupabaseClient()
    .from('evidence_files')
    .select('*')
    .eq('appraisal_id', appraisalId)
    .order('uploaded_at', { ascending: false });

  if (error) throw error;
  return (data ?? []) as EvidenceFileRecord[];
}

export async function uploadEvidenceFile(
  input: UploadEvidenceInput
): Promise<EvidenceFileRecord> {
  const supabase = getSupabaseClient();
  const userId = await getCurrentUserId();
  const evidenceId = crypto.randomUUID();
  const path = `${userId}/${evidenceId}/${safeFileName(input.file.name)}`;

  const { data: metadata, error: metadataError } = await supabase
    .from('evidence_files')
    .insert({
      id: evidenceId,
      faculty_user_id: userId,
      department_id: input.departmentId,
      appraisal_id: input.appraisalId,
      category_id: input.categoryId ?? null,
      file_name: input.file.name,
      storage_path: path,
      content_type: input.file.type || 'application/octet-stream',
      byte_size: input.file.size,
      description: input.description ?? null,
      uploaded_by: userId,
    })
    .select('*')
    .single();

  if (metadataError) throw metadataError;

  const { error: uploadError } = await supabase.storage
    .from(BUCKET)
    .upload(path, input.file, {
      contentType: input.file.type || 'application/octet-stream',
      upsert: false,
    });

  if (uploadError) {
    await supabase.from('evidence_files').delete().eq('id', evidenceId);
    throw uploadError;
  }

  return metadata as EvidenceFileRecord;
}

export async function attachExternalEvidence(
  input: ExternalEvidenceInput
): Promise<EvidenceFileRecord> {
  const userId = await getCurrentUserId();
  const { data, error } = await getSupabaseClient()
    .from('evidence_files')
    .insert({
      faculty_user_id: userId,
      department_id: input.departmentId,
      appraisal_id: input.appraisalId,
      category_id: input.categoryId ?? null,
      file_name: input.fileName.trim(),
      external_url: input.externalUrl.trim(),
      description: input.description ?? null,
      uploaded_by: userId,
    })
    .select('*')
    .single();

  if (error) throw error;
  return data as EvidenceFileRecord;
}

export async function linkEvidenceToKraKpiItem(
  evidenceId: string,
  kraKpiItemId: string
) {
  const { data: userId, error: userError } =
    await getSupabaseClient().auth.getUser();
  if (userError) throw userError;
  if (!userId.user) throw new Error('Sign in to link evidence.');

  const { data, error } = await getSupabaseClient()
    .from('evidence_links')
    .insert({
      evidence_id: evidenceId,
      kra_kpi_item_id: kraKpiItemId,
      linked_by: userId.user.id,
    })
    .select('*')
    .single();

  if (error) throw error;
  return data;
}

export async function linkEvidenceToActivity(
  evidenceId: string,
  activityEntryId: string
) {
  const { data: authData, error: authError } =
    await getSupabaseClient().auth.getUser();
  if (authError) throw authError;
  if (!authData.user) throw new Error('Sign in to link evidence.');

  const { data, error } = await getSupabaseClient()
    .from('evidence_links')
    .insert({
      evidence_id: evidenceId,
      activity_entry_id: activityEntryId,
      linked_by: authData.user.id,
    })
    .select('*')
    .single();

  if (error) throw error;
  return data;
}

export async function updateEvidenceDetails(
  evidenceId: string,
  updates: { fileName?: string; description?: string | null; externalUrl?: string | null }
): Promise<EvidenceFileRecord> {
  const payload: Record<string, unknown> = {};
  if (updates.fileName !== undefined) payload.file_name = updates.fileName.trim();
  if (updates.description !== undefined) payload.description = updates.description;
  if (updates.externalUrl !== undefined) payload.external_url = updates.externalUrl;

  if (Object.keys(payload).length === 0) {
    throw new Error('No evidence metadata changes were supplied.');
  }

  const { data, error } = await getSupabaseClient()
    .from('evidence_files')
    .update(payload)
    .eq('id', evidenceId)
    .select('*')
    .single();

  if (error) throw error;
  return data as EvidenceFileRecord;
}

export async function deleteEvidence(evidenceId: string) {
  const supabase = getSupabaseClient();
  const { data: evidence, error: readError } = await supabase
    .from('evidence_files')
    .select('id,storage_path')
    .eq('id', evidenceId)
    .single();

  if (readError) throw readError;

  if (evidence.storage_path) {
    const { error: storageError } = await supabase.storage
      .from(BUCKET)
      .remove([evidence.storage_path]);
    if (storageError) throw storageError;
  }

  const { error } = await supabase
    .from('evidence_files')
    .delete()
    .eq('id', evidenceId);
  if (error) throw error;
}

export async function createEvidenceDownloadUrl(
  evidence: EvidenceFileRecord,
  expiresInSeconds = 60
): Promise<string | null> {
  if (!evidence.storage_path) return evidence.external_url;
  const { data, error } = await getSupabaseClient().storage
    .from(BUCKET)
    .createSignedUrl(evidence.storage_path, expiresInSeconds);

  if (error) throw error;
  return data.signedUrl;
}

export async function verifyEvidence(
  evidenceId: string,
  decision: 'verified' | 'rejected',
  remarks?: string | null
) {
  const { data, error } = await getSupabaseClient().rpc('verify_evidence', {
    p_evidence_id: evidenceId,
    p_decision: decision,
    p_remarks: remarks ?? null,
  });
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
