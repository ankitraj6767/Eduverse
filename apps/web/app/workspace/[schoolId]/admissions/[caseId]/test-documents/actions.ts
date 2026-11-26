'use server';

import { redirect } from 'next/navigation';
import { ApiError } from '../../../../../../lib/api';
import { newSyntheticDocument } from '../../../../../../lib/admission-document-content-api';
import { documentLabel } from '../../../../../../lib/admission-document-content-contracts';
import { syntheticCase } from './access';

export async function createSyntheticSlot(schoolId: string, caseId: string, _prior: string, form: FormData) {
  const label = documentLabel.safeParse(form.get('label'));
  if (!label.success || form.get('synthetic') !== 'yes')
    return 'Add a fictional label and confirm that this is a synthetic test slot.';
  const context = await syntheticCase(schoolId, caseId);
  let id: string;
  try {
    id = (await newSyntheticDocument(context.token, context.school.id, context.caseId, label.data)).id;
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) return 'Sign in again before creating a test slot.';
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) return 'This test case is no longer available.';
    return 'The test slot could not be confirmed. Refresh the case before trying again.';
  }
  redirect(context.documentsUrl + '/' + id);
}
