import { z } from 'zod';

const points = z.number().min(0).max(999999.99).refine((value) => Number(value.toFixed(2)) === value);
export const releasedExamResultSchema = z.object({
  version: z.number().int().min(1).max(Number.MAX_SAFE_INTEGER),
  status: z.enum(['SCORED', 'ABSENT', 'EXEMPT']),
  points: points.nullish().transform((value) => value ?? null),
  maximumPoints: points.refine((value) => value >= 0.01),
  gradeLabel: z.string().trim().max(80).nullish(),
}).refine((row) => row.status === 'SCORED'
  ? row.points !== null && row.points <= row.maximumPoints
  : row.points === null);

export const resultQuerySchema = z.discriminatedUnion('view', [
  z.object({ view: z.literal('self'), after: z.uuid().optional(), child: z.undefined().optional(), childAfter: z.undefined().optional() }),
  z.object({ view: z.literal('family'), after: z.uuid().optional(), child: z.uuid().optional(), childAfter: z.uuid().optional() }),
]);
type ExamResultQuery = z.output<typeof resultQuerySchema>;

export function pointsText(value: number) {
  return value.toFixed(2);
}
export function personalExamResultUrl(school: string, exam: string, query: ExamResultQuery) {
  const values = new URLSearchParams({ view: query.view, ...(query.after ? { after: query.after } : {}) });
  if (query.view === 'family') {
    if (query.child) values.set('child', query.child);
    if (query.childAfter) values.set('childAfter', query.childAfter);
  }
  return '/workspace/' + school + '/my-exams/' + exam + '/result?' + values;
}

export const ownExamPrintQuery=z.strictObject({after:z.uuid().optional()});
export function ownExamPrintUrl(school:string,exam:string,after?:string){
  return '/workspace/'+school+'/my-exams/'+exam+'/result/print'+(after?'?'+new URLSearchParams({after}):'');
}
