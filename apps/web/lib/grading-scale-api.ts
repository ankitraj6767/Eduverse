import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { SCALE_PAGE, scaleDetailSchema, scaleSummarySchema, type ScaleDraft } from './grading-scale-contracts';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/exam-grading-scales';
export async function gradingScales(token: string, school: string, after?: string) {
  const options = new URLSearchParams({ limit: String(SCALE_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  return z.array(scaleSummarySchema).max(SCALE_PAGE + 1).parse(await (await response(root(school) + '?' + options, token)).json());
}
export async function gradingScale(token: string, school: string, id: string) {
  return (await gradingScalePolicyReview(token, school, id)).scale;
}
export async function gradingScalePolicyReview(token: string, school: string, id: string) {
  const wire = await response(root(school) + '/' + z.uuid().parse(id), token);
  const contentType = wire.headers.get('content-type')?.trim() ?? '';
  const completeExample = wire.status === 200 && !wire.headers.has('content-range') &&
    /^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(contentType);
  const scale = scaleDetailSchema.parse(await wire.json());
  if (scale.id !== id) throw new Error('Unexpected grading scale version');
  return { scale, completeExample };
}
export async function createScaleVersion(token: string, school: string, draft: ScaleDraft, expectedVersion: number) {
  const responseValue = await response(root(school), token, { ...draft, expectedVersion }, 'POST');
  if (responseValue.status !== 201) throw new ApiError(responseValue.status);
  const result = scaleDetailSchema.parse(await responseValue.json());
  if (result.key !== draft.key || result.label !== draft.label || result.version !== expectedVersion + 1 ||
      result.bands.length !== draft.bands.length || result.bands.some(({ minimumPercent, gradeLabel }, index) =>
        minimumPercent !== draft.bands[index].minimumPercent || gradeLabel !== draft.bands[index].gradeLabel))
    throw new Error('Unexpected grading scale version');
  return result;
}
