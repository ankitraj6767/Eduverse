'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { createReportTemplate, reportTemplate } from '../../../../lib/report-template-api';
import { REPORT_TEMPLATE_CONFIGURE, newReportTemplate, reportTemplateEdit, reportTemplateUrl } from '../../../../lib/report-template-contracts';

export type TemplateSaveState = {
  kind: 'idle' | 'error' | 'conflict' | 'success';
  message?: string;
  saved?: { id: string; version: number };
};

export async function appendTemplate(rawSchool: string, rawSource: string | undefined, form: FormData): Promise<TemplateSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const school = schoolIdSchema.safeParse(rawSchool);
  const source = rawSource === undefined ? undefined : schoolIdSchema.safeParse(rawSource);
  if (!school.success || source?.success === false) return { kind: 'error', message: 'This template is unavailable.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before saving.' };
  const kinds = form.getAll('kind');
  const headings = form.getAll('heading');
  const invalid: TemplateSaveState = { kind: 'error', message: 'Enter a valid template name and one to four different sections with plain-text headings.' };
  if (kinds.length !== headings.length || kinds.length > 4) return invalid;
  const edit = reportTemplateEdit.safeParse({ label: form.get('label'), sections: kinds.map((kind, index) => ({ kind, heading: headings[index] })) });
  if (!edit.success) return invalid;
  try {
    const schoolMembership = (await memberships(token)).find(({ id }) => id === school.data);
    if (!schoolMembership?.permissions.includes(REPORT_TEMPLATE_CONFIGURE)) return { kind: 'error', message: 'You cannot change report card templates for this school.' };
    // Derive the immutable parent and its expected version from the backend, not form fields.
    const parent = source ? await reportTemplate(token, school.data, source.data) : undefined;
    const normalized = newReportTemplate.safeParse({
      ...edit.data, key: parent?.key ?? form.get('key'), expectedVersion: parent?.version ?? 0,
    });
    if (!normalized.success) return { kind: 'error', message: 'Use a template key starting with a lowercase letter, followed by lowercase letters, digits or hyphens.' };
    const saved = await createReportTemplate(token, school.data, normalized.data);
    revalidatePath(reportTemplateUrl(school.data));
    return { kind: 'success', message: 'The new immutable version was saved.', saved: { id: saved.id, version: saved.version } };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before saving.' };
      if (error.status === 403 || error.status === 404) return { kind: 'error', message: 'This template is no longer available for you to configure.' };
      if (error.status === 409) return { kind: 'conflict', message: source
        ? 'A newer version already exists. Your changes were not saved. Copy your draft if needed, then open the latest version from the catalog.'
        : 'This template key already exists. Your changes were not saved. Choose a different key or open the current version from the catalog.' };
      if (error.status === 400) return invalid;
    }
    return { kind: 'error', message: 'We could not confirm the save. Check the template catalog before trying again.' };
  }
}
