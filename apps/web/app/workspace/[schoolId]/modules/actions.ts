'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';
import { moduleEpochFence } from '../../../../lib/module-epoch-fence';
import { moduleSettings, moduleKeySchema, saveModuleSetting, UnconfirmedModuleSetting, type ModuleSetting } from '../../../../lib/school-modules';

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
  let epoch:string|null=null;
  try{
    // Observe the exact native setting under current permission before
    // creating a local epoch; never let an arbitrary browser revision or
    // unauthorized legacy request hold another module's scope.
    const rows=(await moduleSettings(access,school,{requireCompleteResponse:true})).filter(row=>row.key===key);
    if(rows.length!==1||access!==await sessionToken())return {kind:'error',message:'The current module could not be verified.'};
    epoch=moduleEpochFence.observe(school,key,rows[0].revision);
    if(rows[0].revision!==Number(raw)||!epoch)return {kind:'conflict',message:'An earlier module change is unresolved or the review changed. Reload before making another change.'};
  }catch(error){
    if(error instanceof ApiError&&error.status===401)return {kind:'error',message:'Sign in again before changing module settings.'};
    if(error instanceof ApiError&&error.status===403)return {kind:'error',message:'You don’t have permission to change this module.'};
    return {kind:'error',message:'The current module could not be verified.'};
  }
  if(!epoch)return {kind:'conflict',message:'The current module review is unavailable. Reload before making another change.'};
  const attempt=moduleEpochFence.begin(school,key,Number(raw),epoch);
  if(!attempt)return {kind:'conflict',message:'An earlier module change is unresolved or the review changed. Reload before making another change.'};
  try {
    const setting = await saveModuleSetting(access, school, key, enabled === 'true', Number(raw));
    moduleEpochFence.settle(attempt,'known',setting.revision);
    revalidatePath('/workspace/' + school + '/modules');
    return {kind: 'success', setting, message: 'Module settings saved.'};
  } catch (error) {
    // A received ordinary rejection cannot have committed this exact native
    // CAS. Unverified/malformed/lost replies hold the local scope.
    moduleEpochFence.settle(attempt,error instanceof ApiError&&[400,401,403,404,409,415].includes(error.status)?'known':'uncertain');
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
