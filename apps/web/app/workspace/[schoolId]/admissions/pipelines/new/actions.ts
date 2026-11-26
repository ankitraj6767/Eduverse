'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { redirect } from 'next/navigation';
import { ApiError, memberships, response } from '../../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../../lib/auth';
import { validatePipeline } from '../../../../../../lib/admission-builder-contracts';
import { pipelineView } from '../../../../../../lib/admission-contracts';
import { schoolIdSchema } from '../../../../../../lib/contracts';

export type CreatePipelineState = { errors: string[] };
const error = (message: string): CreatePipelineState => ({ errors: [message] });

export async function publishPipeline(rawSchool: string, input: unknown, confirmed: boolean): Promise<CreatePipelineState> {
  if ((await headers()).get('origin') !== appOrigin()) return error('Request not permitted.');
  const id = schoolIdSchema.safeParse(rawSchool);
  if (!id.success) return error('School workspace not available.');
  const token = await sessionToken();
  if (!token) return error('Sign in again before creating a pipeline.');
  if (confirmed !== true) return error('Confirm that the published pipeline cannot be edited.');
  const checked = validatePipeline(input);
  if ('errors' in checked) return checked;
  let pipelineId: string;
  try {
    const school = (await memberships(token)).find((item) => item.id === id.data);
    if (!school?.permissions.includes('admissions.configure')) return error('You do not have permission to create a pipeline.');
    const result = await response('/api/v1/schools/' + school.id + '/admission-pipelines', token, checked.draft, 'POST');
    if (result.status !== 201) throw new Error('Unexpected pipeline response status');
    pipelineId = pipelineView.parse(await result.json()).id;
  } catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 400) return error('The school API rejected this pipeline. Check the entry, outcomes and transitions.');
      if (cause.status === 401) return error('Sign in again before creating a pipeline.');
      if (cause.status === 403) return error('You do not have permission to create a pipeline.');
    }
    return error('We could not confirm creation. Check the pipeline list before trying again.');
  }
  const base = '/workspace/' + id.data + '/admissions';
  revalidatePath(base);
  redirect(base + '/pipelines/' + pipelineId);
}
