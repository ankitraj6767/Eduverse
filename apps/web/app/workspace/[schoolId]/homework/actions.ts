'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { createHomework, homeworkOptions, publishHomework, exactClassHomework, currentHomeworkManager } from '../../../../lib/homework-api';
import {immutableHomeworkBasis,savedHomeworkPath,sealSavedHomework} from '../../../../lib/homework-saved-draft';
import { HOMEWORK_MANAGE, homeworkPublicationSchema, homeworkScopeSchema, exactHomeworkScopeSchema, exactHomeworkIdSchema, newHomeworkSchema, type HomeworkScope } from '../../../../lib/homework-contracts';

export type HomeworkState = { kind: 'idle' | 'success' | 'error' | 'conflict' | 'unconfirmed'; message?: string; draftPath?:string; saved?: { published: boolean; revision: number } };
const error = (message: string): HomeworkState => ({ kind: 'error', message });
const draftUnconfirmed: HomeworkState = { kind: 'unconfirmed',
  message: 'We could not confirm the draft was saved. Check the class homework list before trying again.' };
const publicationUnconfirmed:HomeworkState={kind:'unconfirmed',
  message:'We could not confirm the publication change. Reload this homework to check the current status before taking another action.'};

async function authorize(value: HomeworkScope) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: error('Request not permitted.') };
  const scope = homeworkScopeSchema.safeParse(value);
  if (!scope.success) return { error: error('Select a valid school class.') };
  const token = await sessionToken();
  if (!token) return { error: error('Sign in again before changing class homework.') };
  const school = (await memberships(token)).find(({ id }) => id === scope.data.schoolId);
  if (!school?.permissions.includes(HOMEWORK_MANAGE)) return { error: error('You cannot change homework for this class.') };
  const options = await homeworkOptions(token, scope.data);
  if (!options.canManage) return { error: error('You cannot change homework for this class.') };
  return { scope: scope.data, token, options };
}

function failure(cause: unknown, fallback = error('The update could not be confirmed. Check the class homework list before retrying.')): HomeworkState {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return error('Check the subject, term and due date and try again.');
    if (cause.status === 401) return error('Sign in again before changing class homework.');
    if (cause.status === 403) return error('You cannot change homework for this class.');
    if (cause.status === 404) return error('That class, homework, term or subject is no longer available here.');
    if (cause.status === 409) return { kind: 'conflict', message: 'Homework changed. Reload to review the latest publication status before trying again.' };
  }
  return fallback;
}

export async function saveHomeworkDraft(scope: HomeworkScope, form: FormData): Promise<HomeworkState> {
  try {
    const auth = await authorize(scope);
    if (auth.error) return auth.error;
    const body = newHomeworkSchema.safeParse(Object.fromEntries(['termId', 'subjectId', 'title', 'instructions', 'dueOn'].map((key) => [key, form.get(key)])));
    if (!body.success) return error('Enter a title, instructions and due date, and choose a term and subject.');
    const term = auth.options.terms.find(({ id }) => id === body.data.termId);
    if (!term || !auth.options.subjects.some(({ id }) => id === body.data.subjectId)) return error('Choose a term and subject from this class’s school year.');
    if (body.data.dueOn < term.startsOn || body.data.dueOn > term.endsOn) return error('Choose a due date within the selected term.');
    try {
      const saved=await createHomework(auth.token, auth.scope, body.data);
      revalidatePath('/workspace/' + auth.scope.schoolId + '/homework');
      let draftPath:string|undefined;
      // A local navigation failure must not undo a verified creation receipt.
      try{
        const ticket=await sealSavedHomework(key(),auth.token,auth.scope,saved);
        if(ticket)draftPath=savedHomeworkPath(auth.scope.schoolId,ticket);
      }catch{}
      return { kind: 'success', message: 'Homework draft saved. It is not visible to linked families.', ...(draftPath?{draftPath}:{}) };
    } catch (cause) { return failure(cause, draftUnconfirmed); }
  } catch (cause) { return failure(cause, error('The class or its draft options could not be checked. No draft was sent.')); }
}

export async function setHomeworkPublication(scope: HomeworkScope, rawId: string, form: FormData): Promise<HomeworkState> {
  let attempted=false,acknowledged=false;
  try {
    if((await headers()).get('origin')!==appOrigin())return error('Request not permitted.');
    const exact=exactHomeworkScopeSchema.safeParse(scope),id=exactHomeworkIdSchema.safeParse(rawId);
    if(!exact.success||!id.success)return error('Reload the homework before changing publication.');
    if(form.getAll('confirm').length!==1||form.get('confirm')!=='on')
      return error('Confirm that you want to change family portal visibility.');
    const body=homeworkPublicationSchema.safeParse({id:id.data,published:form.get('published'),expectedRevision:form.get('expectedRevision')});
    if(!body.success||form.getAll('published').length!==1||form.getAll('expectedRevision').length!==1||
      form.get('expectedRevision')!==String(body.data.expectedRevision))return error('Reload the homework before changing publication.');
    const token=await sessionToken();
    if(!token)return error('Sign in again before changing class homework.');
    const manager=await currentHomeworkManager(token,exact.data,sessionToken);
    if(!manager)return error('You cannot change homework for this class.');
    const before=await exactClassHomework(token,exact.data,id.data);
    if(before.revision!==body.data.expectedRevision||before.published===body.data.published)
      return {kind:'conflict',message:'Homework changed. Reload to review the latest publication status before trying again.'};
    const current=await currentHomeworkManager(token,exact.data,sessionToken);
    if(!current||current.slug!==manager.slug)return error('Current class homework authority could not be verified. No publication change was sent.');
    attempted=true;
    const result=await publishHomework(token,exact.data,body.data);
    acknowledged=true;
    if(immutableHomeworkBasis(result)!==immutableHomeworkBasis(before))return publicationUnconfirmed;
    const after=await currentHomeworkManager(token,exact.data,sessionToken);
    if(!after||after.slug!==manager.slug)return publicationUnconfirmed;
    const readback=await exactClassHomework(token,exact.data,id.data);
    const final=await currentHomeworkManager(token,exact.data,sessionToken);
    if(!final||final.slug!==manager.slug||JSON.stringify(result)!==JSON.stringify(readback))return publicationUnconfirmed;
    revalidatePath('/workspace/' + exact.data.schoolId + '/homework');
    revalidatePath('/workspace/' + exact.data.schoolId + '/my-homework');
    return { kind: 'success', saved: { published: result.published, revision: result.revision }, message: result.published ?
      'Published for linked families. No notifications were sent.' : 'Withdrawn from the family portal. No notifications were sent.' };
  } catch (cause) {
    return acknowledged?publicationUnconfirmed:failure(cause,attempted?publicationUnconfirmed:undefined);
  }
}
