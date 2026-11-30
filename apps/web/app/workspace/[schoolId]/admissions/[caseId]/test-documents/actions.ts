'use server';

import { redirect } from 'next/navigation';
import { ApiError } from '../../../../../../lib/api';
import { newSyntheticDocument } from '../../../../../../lib/admission-document-content-api';
import { documentLabel } from '../../../../../../lib/admission-document-content-contracts';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { syntheticCase } from './access';

export type SyntheticSlotResult = { kind: 'idle' | 'error' | 'unconfirmed'; message: string };

export async function createSyntheticSlot(schoolId: string, caseId: string, form: FormData, caseListAfter?: string): Promise<SyntheticSlotResult> {
  const label = documentLabel.safeParse(form.get('label'));
  if (!label.success || form.get('synthetic') !== 'yes')
    return { kind: 'error', message: 'Add a fictional label and confirm that this is a synthetic test slot.' };
  const returnCursor = schoolIdSchema.optional().safeParse(caseListAfter);
  if (!returnCursor.success)
    return { kind: 'error', message: 'Reopen the test document list before creating a slot.' };
  const context = await syntheticCase(schoolId, caseId);
  let id: string;
  try {
    id = (await newSyntheticDocument(context.token, context.school.id, context.caseId, label.data)).id;
  } catch (error) {
    if (error instanceof ApiError && error.status === 401) return { kind: 'error', message: 'Sign in again before creating a test slot.' };
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) return { kind: 'error', message: 'This test case is no longer available.' };
    return { kind: 'unconfirmed', message: 'The test slot could not be confirmed. Check this case’s slots before creating another.' };
  }
  // A newly created slot need not belong to the current document page.
  // Preserve the originating admissions queue context, not that document cursor.
  const suffix = returnCursor.data ? '?' + new URLSearchParams({ caseListAfter: returnCursor.data }) : '';
  redirect(context.documentsUrl + '/' + id + suffix);
}
