import { z } from 'zod';
import { subjectSchema, termSchema } from './curriculum-contracts.ts';

export const HOMEWORK_READ = 'academics.assignments.read';
export const HOMEWORK_MANAGE = 'academics.assignments.manage';
export const HOMEWORK_PAGE = 30;
export const homeworkScopeSchema = z.object({ schoolId: z.uuid(), yearId: z.uuid(), classId: z.uuid() });
export type HomeworkScope = z.output<typeof homeworkScopeSchema>;
// Exact known-item paths do not accept aliases or nil UUIDs. Existing list
// and curriculum flows retain their original independent scope validation.
export const exactHomeworkIdSchema=z.uuid().refine(v=>v.length===36&&v===v.toLowerCase()&&v!=='00000000-0000-0000-0000-000000000000');
export const exactHomeworkScopeSchema=z.strictObject({schoolId:exactHomeworkIdSchema,yearId:exactHomeworkIdSchema,classId:exactHomeworkIdSchema});

export const homeworkOptionsSchema = z.object({ terms: z.array(termSchema).max(100), subjects: z.array(subjectSchema).max(400), canManage: z.boolean() });
export const newHomeworkSchema = z.object({
  termId: z.uuid(), subjectId: z.uuid(), title: z.string().trim().min(1).max(140),
  instructions: z.string().trim().min(1).max(4000), dueOn: z.iso.date(),
});
export type NewHomework = z.output<typeof newHomeworkSchema>;
const subjectLabel = z.string().min(1).max(100);
export const homeworkSchema = newHomeworkSchema.extend({
  id: z.uuid(), subjectLabel, published: z.boolean(), revision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
// Exact native GET/PUT evidence must preserve every stored character.
const rawNonblank=(max:number)=>z.string().min(1).max(max).refine(v=>v.trim().length>0&&!/[\u0000\p{Cs}]/u.test(v));
export const exactHomeworkItemSchema=z.strictObject({
  id:exactHomeworkIdSchema,termId:exactHomeworkIdSchema,subjectId:exactHomeworkIdSchema,
  subjectLabel:rawNonblank(100),title:rawNonblank(140),instructions:rawNonblank(4000),dueOn:z.iso.date(),
  published:z.boolean(),revision:z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
export const familyHomeworkSchema = newHomeworkSchema.pick({ title: true, instructions: true, dueOn: true }).extend({
  id: z.uuid(), classLabel: z.string().min(1).max(100), section: z.string().min(1).max(80), subjectLabel,
});
export const homeworkPublicationSchema = z.object({
  id: z.uuid(), published: z.enum(['true', 'false']).transform((value) => value === 'true'),
  expectedRevision: z.string().regex(/^(0|[1-9][0-9]{0,15})$/).transform(Number)
    .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1)),
});
export type HomeworkPublication = z.output<typeof homeworkPublicationSchema>;

export function homeworkUrl(scope: HomeworkScope, after?: string) {
  return '/workspace/' + scope.schoolId + '/homework?' + new URLSearchParams({
    year: scope.yearId, class: scope.classId, ...(after ? { after } : {}),
  });
}
