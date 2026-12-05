import { z } from 'zod';

const points = z.number().min(0).max(999999.99).refine((value) => Number(value.toFixed(2)) === value);
const releasedVersion = z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
export const releasedExamResultSchema = z.object({
  version: releasedVersion,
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
/** Exact ratio from the validated released points; not an official grade or weighted mark. */
export function releasedExamPointsPercentage(result: z.output<typeof releasedExamResultSchema>): string | null {
  if (result.status !== 'SCORED' || result.points === null) return null;
  const earned = BigInt(pointsText(result.points).replace('.', ''));
  const maximum = BigInt(pointsText(result.maximumPoints).replace('.', ''));
  // Round the ratio once, in integer hundredths of one percentage point.
  const percentHundredths = (20_000n * earned + maximum) / (2n * maximum);
  // Avoid showing a fractional nonzero score as a zero or a non-perfect score as perfect.
  if (percentHundredths === 0n && earned > 0n) return '<0.01%';
  if (percentHundredths === 10_000n && earned < maximum) return '>99.99%';
  return pointsText(Number(percentHundredths) / 100) + '%';
}
export function personalExamResultUrl(school: string, exam: string, query: ExamResultQuery) {
  const values = new URLSearchParams({ view: query.view, ...(query.after ? { after: query.after } : {}) });
  if (query.view === 'family') {
    if (query.child) values.set('child', query.child);
    if (query.childAfter) values.set('childAfter', query.childAfter);
  }
  return '/workspace/' + school + '/my-exams/' + exam + '/result?' + values;
}

const ownExamPrintVersion=z.string().regex(/^[1-9][0-9]{0,15}$/).transform(Number)
  .pipe(releasedVersion);
export const ownExamPrintQuery=z.strictObject({after:z.uuid().optional(),version:ownExamPrintVersion.optional()});
export function ownExamPrintUrl(school:string,exam:string,version:number,after?:string){
  const query=new URLSearchParams({version:String(version),...(after?{after}:{})});
  ownExamPrintQuery.parse(Object.fromEntries(query));
  return '/workspace/'+school+'/my-exams/'+exam+'/result/print?'+query;
}
