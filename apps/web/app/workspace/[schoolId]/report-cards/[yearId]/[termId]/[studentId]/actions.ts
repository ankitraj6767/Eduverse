'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../../../lib/auth';
import { reportCardContext, reportCardDraft, saveReportCardDraft } from '../../../../../../../lib/report-card-draft-api';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT, reportCardDraftInputSchema, reportCardDraftUrl, reportCardScopeSchema, reportDraftUnconfirmedMessage } from '../../../../../../../lib/report-card-draft-contracts';
import { reportTemplate } from '../../../../../../../lib/report-template-api';

export type CardSaveState = { kind: 'idle' | 'error' | 'conflict' | 'success' | 'unconfirmed'; message?: string; version?: number };

export async function appendDraft(rawScope: unknown, form: FormData): Promise<CardSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const scope = reportCardScopeSchema.safeParse(rawScope);
  if (!scope.success) return { kind: 'error', message: 'This report card is unavailable.' };
  const input = reportCardDraftInputSchema.safeParse({
    templateId: form.get('templateId'), expectedRevision: form.get('expectedRevision'),
    teacherRemarks: form.get('teacherRemarks'), principalRemarks: form.get('principalRemarks'),
  });
  if (!input.success || form.get('confirm') !== 'on') return { kind: 'error', message: 'Check the template, confirm the private draft, and enter only valid plain-text remarks.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before saving.' };
  const conflict: CardSaveState = { kind: 'conflict', message: 'A newer draft already exists. Nothing was saved. Copy any remarks you want to keep, then open the latest draft.' };
  const denied: CardSaveState = { kind: 'error', message: 'This report card is no longer available for you to change.' };

  let attempted = false;
  try {
    const school = (await memberships(token)).find(({ id }) => id === scope.data.schoolId);
    if (!school?.permissions.includes(REPORT_CARD_DRAFT)) return denied;
    await reportCardContext(token, scope.data);
    const current = await reportCardDraft(token, scope.data);
    if ((current?.cardRevision ?? 0) !== input.data.expectedRevision) return conflict;
    if ((input.data.principalRemarks || current?.content.principalRemarks) && !school.permissions.includes(REPORT_CARD_APPROVE)) {
      return { kind: 'error', message: 'An authorized approver must save a new draft if it contains or would replace principal remarks.' };
    }
    const template = await reportTemplate(token, school.id, input.data.templateId, true);
    const kinds = new Set(template.sections.map(({ kind }) => kind));
    if ((input.data.teacherRemarks && !kinds.has('TEACHER_REMARKS')) ||
        (input.data.principalRemarks && !kinds.has('PRINCIPAL_REMARKS'))) {
      return { kind: 'error', message: 'Remarks must match the sections in this exact template.' };
    }
    try {
      if (template.id !== input.data.templateId) return { kind: 'error', message: 'This exact template could not be verified.' };
      attempted = true;
      const saved = await saveReportCardDraft(token, scope.data, input.data, current?.id ?? null, template);
      revalidatePath(reportCardDraftUrl(scope.data));
      return { kind: 'success', message: 'Private draft saved. It has not been published.', version: saved.version };
    } catch (error) {
      if (!(error instanceof ApiError && error.status === 409)) throw error;
      const latest = await reportCardDraft(token, scope.data);
      if ((latest?.cardRevision ?? 0) !== input.data.expectedRevision) return conflict;
      return { kind: 'error', message: 'This draft could not be created with the selected template and current school records. Check enabled modules before trying again.' };
    }
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before saving.' };
      if (error.status === 403 || error.status === 404) return denied;
      if (error.status === 400) return { kind: 'error', message: 'Check the selected template and remarks, then try again.' };
    }
    return attempted ? { kind: 'unconfirmed', message: reportDraftUnconfirmedMessage } :
      { kind: 'error', message: 'The current draft or template could not be checked. Try again.' };
  }
}
