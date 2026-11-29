'use server';

import { redirect } from 'next/navigation';
import { ApiError } from '../../../../../../lib/api';
import { newSyntheticDocument } from '../../../../../../lib/admission-document-content-api';
import { documentLabel } from '../../../../../../lib/admission-document-content-contracts';
import { syntheticCase } from './access';

export type SyntheticSlotResult = { kind: 'idle' | 'error' | 'unconfirmed'; message: string };

export async function createSyntheticSlot(schoolId: string, caseId: string, form: FormData): Promise<SyntheticSlotResult> {
  const label = documentLabel.safeParse(form.get('label'));
  if (!label.success || form.get('synthetic') !== 'yes')
    return { kind: 'error', message: 'Add a fictional label and confirm that this is a synthetic test slot.' };
  const context = await syntheticCase(schoolId, caseId);
  let id: string;
  try {
    id = (await newSyntheticDocument(context.token, context.school.id, context.caseId, label.data)).id;
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) return { kind: 'error', message: 'Sign in again before creating a test slot.' };
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) return { kind: 'error', message: 'This test case is no longer available.' };
    return { kind: 'unconfirmed', message: 'The test slot could not be confirmed. Check this case’s slots before creating another.' };
  }
  redirect(context.documentsUrl + '/' + id);
}
