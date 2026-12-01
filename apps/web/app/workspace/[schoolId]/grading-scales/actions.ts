'use server';
import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { EXAMS_MANAGE } from '../../../../lib/exam-contracts';
import { createScaleVersion, gradingScale } from '../../../../lib/grading-scale-api';
import { scaleDraftSchema } from '../../../../lib/grading-scale-contracts';

export type ScaleReply = { kind: 'idle' | 'error' | 'conflict' | 'uncertain'; message?: string };
const problem = (message: string): ScaleReply => ({ kind: 'error', message });
export async function appendScale(rawSchool: string, rawBase: string | null, form: FormData): Promise<ScaleReply> {
  let destination: string;
  try {
    if ((await headers()).get('origin') !== appOrigin()) return problem('Request not permitted.');
    if (form.get('confirm') !== 'on') return problem('Confirm that you reviewed the exact bands to save permanently.');
    const id = schoolIdSchema.safeParse(rawSchool);
    const baseId = rawBase === null ? null : schoolIdSchema.safeParse(rawBase);
    if (!id.success || (baseId && !baseId.success)) return problem('Select a valid school and grading scale.');
    const token = await sessionToken();
    if (!token) return problem('Sign in again before saving a scale.');
    const school = (await memberships(token)).find((item) => item.id === id.data);
    if (!school?.permissions.includes(EXAMS_MANAGE)) return problem('You cannot manage grading scales for this school.');
    const base = baseId ? await gradingScale(token, school.id, baseId.data) : null;
    if (base?.version === Number.MAX_SAFE_INTEGER) return problem('This scale key reached its version limit.');
    const percentages = form.getAll('minimumPercent');
    const grades = form.getAll('gradeLabel');
    if (percentages.length > 20 || percentages.length !== grades.length) return problem('Enter between 1 and 20 complete bands.');
    const value = scaleDraftSchema.safeParse({
      key: base?.key ?? form.get('key'), label: form.get('label'),
      bands: percentages.map((minimumPercent, i) => ({ minimumPercent, gradeLabel: grades[i] })),
    });
    if (!value.success) return problem('Use distinct thresholds and grade labels, include 0%, and enter percentages with up to two decimal places.');
    let created: Awaited<ReturnType<typeof createScaleVersion>>;
    try {
      created = await createScaleVersion(token, school.id, value.data, base?.version ?? 0);
    } catch (cause) {
      // Only the append call can leave a reviewed version possibly committed.
      if (cause instanceof ApiError && cause.status >= 400 && cause.status < 500 && cause.status !== 408) throw cause;
      return { kind: 'uncertain', message: 'Could not confirm whether this grading scale version was saved. Review the latest versions before trying again.' };
    }
    const root = '/workspace/' + school.id + '/grading-scales';
    revalidatePath(root);
    destination = root + '/' + created.id;
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return problem('The school could not accept these bands. Check the labels and thresholds.');
      if (cause.status === 401) return problem('Sign in again before saving a scale.');
      if (cause.status === 403) return problem('Grading scale changes are not available with your permissions or while examinations are disabled.');
      if (cause.status === 404) return problem('That grading scale version is not available in this school.');
      if (cause.status === 409) return { kind: 'conflict', message: 'Another version already exists for this key. Review the latest scale before trying again.' };
    }
    return problem('The change could not be confirmed. Check the grades scale catalog before retrying.');
  }
  redirect(destination);
}
