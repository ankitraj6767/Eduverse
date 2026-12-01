'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { moduleKeySchema, saveModuleSetting, UnconfirmedModuleSetting, type ModuleSetting } from '../../../../lib/school-modules';

export type ModuleState = { kind: 'idle' | 'success' | 'conflict' | 'uncertain' | 'error'; message?: string; setting?: ModuleSetting };

export async function changeModule(school: string, key: string, _previous: ModuleState, form: FormData): Promise<ModuleState> {
  if ((await headers()).get('origin') !== appOrigin() || !schoolIdSchema.safeParse(school).success || !moduleKeySchema.safeParse(key).success)
    return {kind: 'error', message: 'Request not allowed.'};
  const access = await sessionToken();
  if (!access) return {kind: 'error', message: 'Sign in again before changing module settings.'};
  const raw = form.get('revision');
  const enabled = form.get('enabled');
  if (typeof raw !== 'string' || !/^\d{1,16}$/.test(raw) ||
      !Number.isSafeInteger(Number(raw)) || Number(raw) >= Number.MAX_SAFE_INTEGER ||
      (enabled !== 'true' && enabled !== 'false')) return {kind: 'error', message: 'Check the module status and try again.'};
  try {
    const setting = await saveModuleSetting(access, school, key, enabled === 'true', Number(raw));
    revalidatePath('/workspace/' + school + '/modules');
    return {kind: 'success', setting, message: 'Module settings saved.'};
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 401) return {kind: 'error', message: 'Sign in again before changing module settings.'};
      if (error.status === 403) return {kind: 'error', message: 'You don’t have permission to change this module.'};
      if (error.status === 409) return {kind: 'conflict', message: 'Someone else changed this setting. Reload before saving.'};
    }
    if (error instanceof UnconfirmedModuleSetting || error instanceof TypeError ||
        (error instanceof DOMException && error.name === 'TimeoutError') ||
        (error instanceof ApiError && error.status >= 500 && error.status < 600))
      return {kind: 'uncertain', message: 'Could not confirm whether this module setting was saved. Reload the settings before trying again.'};
    return {kind: 'error', message: 'This setting could not be saved right now.'};
  }
}
