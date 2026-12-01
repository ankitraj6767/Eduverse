import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { managedFormFields, managedFormSchema, publicationInputSchema } from './managed-admission-form-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/admission-forms';
export async function managedForms(token: string, school: string) {
  return z.array(managedFormSchema).max(100).parse(await (await response(root(school), token)).json());
}
export async function createManagedForm(token: string, school: string, fields: z.output<typeof managedFormFields>) {
  const result = await response(root(school), token, fields, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  const created = managedFormSchema.parse(await result.json());
  if (created.enabled || created.revision !== 0 || created.formKey !== fields.formKey || created.pipelineId !== fields.pipelineId)
    throw new Error('Unexpected admission form creation');
  return created;
}
export async function changeFormPublication(token: string, school: string, id: string, input: z.output<typeof publicationInputSchema>) {
  const result = await response(root(school) + '/' + z.uuid().parse(id) + '/publication', token, input, 'PUT');
  if (result.status !== 200) throw new ApiError(result.status);
  const updated = managedFormSchema.parse(await result.json());
  if (updated.id !== id || updated.enabled !== input.enabled || updated.revision !== input.expectedRevision + 1)
    throw new Error('Unexpected admission form publication change');
  return updated;
}

const formAnswerSchema = z.object({ label: z.string().min(1).max(100), selected: z.string().min(1).max(60) });
export async function staffFormAnswers(token: string, school: string, caseId: string) {
  const path = '/api/v1/schools/' + z.uuid().parse(school) + '/admission-cases/' + z.uuid().parse(caseId) + '/form-answers';
  try {
    const result = await response(path, token);
    // An accepted or partial response cannot establish the submitted choices or their absence.
    if (result.status !== 200 || result.headers.has('content-range')) {
      void result.body?.cancel().catch(() => {});
      throw new Error('Incomplete application form answers');
    }
    return z.array(formAnswerSchema).max(8).parse(await result.json());
  } catch (cause) {
    // The case page already authorized and loaded the case; 404 here means there was no public form submission.
    if (cause instanceof ApiError && cause.status === 404) return null;
    throw cause;
  }
}
