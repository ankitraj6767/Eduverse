'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, memberships, reviseBranding } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { BRAND_PERMISSION, reviseBrandSchema, schoolIdSchema } from '../../../../lib/contracts';
import { setupBrand } from '../../../../lib/school-setup-review-api';
import { schoolTimezoneChange } from '../../../../lib/school-timezone-review';

export type SaveState = {
  kind: 'idle' | 'error' | 'conflict' | 'success';
  message?: string;
  saved?: Awaited<ReturnType<typeof reviseBranding>>;
};

const staleBranding: SaveState = { kind: 'conflict', message: 'Someone saved a newer version of these settings. Your changes were not saved. Copy anything you want to keep, then reload the latest version before editing again.' };

// Match SchoolService.schoolDisplayName's Java 21 String.strip(), then the
// existing displayName trim in brandConfigurationSchema on the returned JSON.
function confirmedDisplayName(value: string) {
  return value.replace(/^[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+|[\u0009-\u000d\u001c-\u0020\u1680\u2000-\u2006\u2008-\u200a\u2028\u2029\u205f\u3000]+$/gu, '').trim();
}

export async function saveBranding(schoolId: string, form: FormData): Promise<SaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const id = schoolIdSchema.safeParse(schoolId);
  if (!id.success) return { kind: 'error', message: 'School not available.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before saving.' };
  const validated = reviseBrandSchema.safeParse({
    displayName: form.get('displayName'), brandColor: form.get('brandColor'), timezone: form.get('timezone'),
    locale: form.get('locale'), publicEnabled: form.get('publicEnabled') === 'on', expectedRevision: form.get('expectedRevision'),
  });
  if (!validated.success) return { kind: 'error', message: 'Check the school name, color, timezone, and language tag before saving.' };
  try {
    const school = (await memberships(token)).find((item) => item.id === id.data);
    if (!school?.permissions.includes(BRAND_PERMISSION)) return { kind: 'error', message: 'You do not have permission to change these settings.' };
    const current = await setupBrand(token, id.data, school.slug);
    if (current.kind === 'forbidden') return { kind: 'error', message: 'You do not have permission to change these settings.' };
    if (current.kind !== 'available') return { kind: 'error', message: 'Current school settings could not be verified. No save was sent.' };
    if (current.data.brandRevision !== validated.data.expectedRevision) return staleBranding;
    const change = schoolTimezoneChange(id.data, current.data, validated.data.timezone);
    const confirms = form.getAll('schoolTimezoneReview');
    if (change ? confirms.length !== 1 || confirms[0] !== change.confirmation : confirms.length !== 0)
      return { kind: 'error', message: 'Review and confirm the exact school timezone change before saving.' };
    const saved = await reviseBranding(token, id.data, validated.data);
    // A branding save cannot change the school slug; the CAS always advances once.
    if (saved.slug !== school.slug || saved.brandRevision !== validated.data.expectedRevision + 1 ||
        saved.publicEnabled !== validated.data.publicEnabled || saved.timezone !== validated.data.timezone ||
        saved.displayName !== confirmedDisplayName(validated.data.displayName) || saved.brandColor !== validated.data.brandColor)
      throw new Error('Unexpected branding confirmation');
    revalidatePath('/workspace');
    revalidatePath('/workspace/' + id.data);
    revalidatePath('/schools/' + saved.slug);
    return { kind: 'success', message: 'Branding settings saved.', saved };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 409) return staleBranding;
      if (error.status === 400) return { kind: 'error', message: 'Check that the timezone and language tag are valid, then try again.' };
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before saving.' };
      if (error.status === 403 || error.status === 404) return { kind: 'error', message: 'You do not have permission to change these settings.' };
    }
    return { kind: 'error', message: 'We could not confirm the save. Reload the page to check the current settings.' };
  }
}
