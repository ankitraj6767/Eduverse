import { z } from 'zod';

const questionKey = z.string().regex(/^[a-z][a-z0-9-]{0,23}$/);
const questionOption = z.string().trim().min(1).max(60);
const formQuestion = z.object({
  key: questionKey,
  label: z.string().trim().min(1).max(100),
  required: z.boolean(),
  options: z.array(questionOption).min(2).max(10).refine((options) => new Set(options).size === options.length),
});
export const managedFormFields = z.object({
  pipelineId: z.uuid(),
  formKey: z.string().max(48).regex(/^[a-z0-9]+(-[a-z0-9]+)*$/),
  title: z.string().trim().min(1).max(100),
  guidance: z.string().trim().max(600),
  questions: z.array(formQuestion).max(8).refine((questions) => new Set(questions.map(({ key }) => key)).size === questions.length),
});
export const managedFormSchema = managedFormFields.extend({
  id: z.uuid(), enabled: z.boolean(), revision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
export const publicationInputSchema = z.object({
  enabled: z.boolean(),
  expectedRevision: z.string().regex(/^(?:0|[1-9][0-9]{0,15})$/).transform(Number)
    .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1)),
});
export type ManagedForm = z.output<typeof managedFormSchema>;

export function checkManagedForm(raw: unknown) {
  const parsed = managedFormFields.safeParse(raw);
  if (parsed.success) return { value: parsed.data };
  const errors = new Set<string>();
  for (const issue of parsed.error.issues) {
    const [part, index, field] = issue.path;
    if (part === 'pipelineId') errors.add('Choose an admissions pipeline.');
    else if (part === 'formKey') errors.add('Use a form key with 1 to 48 lowercase letters, numbers or single hyphens between groups.');
    else if (part === 'title') errors.add('Enter a title of up to 100 characters.');
    else if (part === 'guidance') errors.add('Keep the instructions within 600 characters.');
    else if (part === 'questions' && typeof index === 'number') {
      if (field === 'key') errors.add('Question ' + (index + 1) + ' needs a valid key starting with a lowercase letter.');
      else if (field === 'options') errors.add('Question ' + (index + 1) + ' needs 2 to 10 distinct options, each with 1 to 60 characters.');
      else errors.add('Complete the wording for question ' + (index + 1) + '.');
    } else errors.add('Use no more than 8 questions, each with a unique key.');
  }
  return { errors: [...errors] };
}
