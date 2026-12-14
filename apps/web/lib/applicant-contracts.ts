import { z } from 'zod';

export const applicantSchool = z.string().max(63).regex(/^[a-z0-9]+(-[a-z0-9]+)*$/);
export const applicantFormKey = z.string().max(48).regex(/^[a-z0-9]+(-[a-z0-9]+)*$/);
export const questionKey = z.string().regex(/^[a-z][a-z0-9-]{0,23}$/);
export const formRoute = z.object({slug: applicantSchool, formKey: applicantFormKey});
export const applicantSignInView = z.enum(['verified-status','receipt-check']);
export function applicantReceiptCheckPath(scope: z.output<typeof formRoute>) {
  const {slug,formKey}=formRoute.parse(scope);
  return '/schools/'+slug+'/apply/'+formKey+'?view=receipt';
}
export const SCHOOL_ADMISSION_LIST_ID = 'school-open-applications';
const title = z.string().min(1).max(100);
export const publicFormSummary = z.object({formKey: applicantFormKey, title});
export const publicFormSchema = publicFormSummary.extend({
  guidance: z.string().max(600),
  questions: z.array(z.object({
    key: questionKey, label: title, required: z.boolean(),
    options: z.array(z.string().min(1).max(60)).min(2).max(10),
  })).max(8).refine((questions) => new Set(questions.map(({key}) => key)).size === questions.length),
});
export const applicationSchema = z.object({
  applicantName: z.string().trim().min(1).max(160),
  answers: z.record(questionKey, z.string().min(1).max(60)).refine((answers) => Object.keys(answers).length <= 8),
});
export const receiptSchema = z.object({
  reference: z.string().regex(/^APP-[0-9A-F]{32}$/),
  outcome: z.enum(['OPEN','ADMITTED','REJECTED','WITHDRAWN']),
  submittedAt: z.iso.datetime({offset:true}),
});
export type FormQuestion = z.output<typeof publicFormSchema>['questions'][number];

export const verifiedApplicantStatusSchema = z.strictObject({
  outcome: receiptSchema.shape.outcome,
  submittedAt: receiptSchema.shape.submittedAt.refine((value) => Number.isFinite(Date.parse(value))),
});
export function verifiedApplicantStatusPath(scope: z.output<typeof formRoute>) {
  const {slug, formKey} = formRoute.parse(scope);
  return '/schools/' + slug + '/apply/' + formKey + '/status';
}
