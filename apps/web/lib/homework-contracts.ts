import { z } from 'zod';
import { subjectSchema, termSchema } from './curriculum-contracts.ts';

export const HOMEWORK_READ = 'academics.assignments.read';
export const HOMEWORK_MANAGE = 'academics.assignments.manage';
export const HOMEWORK_PAGE = 30;
export const homeworkScopeSchema = z.object({ schoolId: z.uuid(), yearId: z.uuid(), classId: z.uuid() });
export type HomeworkScope = z.output<typeof homeworkScopeSchema>;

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
