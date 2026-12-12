import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { FEE_PAGE_SIZE, feeCurrencySchema, feePlanSchema, feeSummarySchema, feePublicationInput, newFeePlanInput } from './fee-plan-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/fee-plans';
const item = (school: string, id: string) => base(school) + '/' + z.uuid().parse(id);
export async function feeCurrencies(token: string, school: string) {
  const result = await response(base(school) + '/currencies', token);
  return z.array(feeCurrencySchema).max(400).parse(await result.json());
}
export async function feePlans(token: string, school: string, after?: string) {
  const query = new URLSearchParams({ limit: String(FEE_PAGE_SIZE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  return z.array(feeSummarySchema).max(FEE_PAGE_SIZE + 1).parse(await (await response(base(school) + '?' + query, token)).json());
}
export class IncompleteFeePlanRead extends Error {
  constructor() { super('Exact fee plan could not be verified'); }
}
export function feePlanReadUnavailable(cause: unknown) {
  return cause instanceof IncompleteFeePlanRead ||
    (cause instanceof ApiError && [429, 502, 503, 504].includes(cause.status)) ||
    (cause instanceof DOMException && cause.name === 'TimeoutError') ||
    (cause instanceof TypeError && cause.message === 'fetch failed');
}
export async function feePlan(token: string, school: string, id: string) {
  const reply = await response(item(school, id), token);
  const media = reply.headers.get('content-type');
  if (reply.status !== 200 || reply.headers.has('content-range') || !media || media.includes(',') ||
      media.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void reply.body?.cancel().catch(() => {});
    throw new IncompleteFeePlanRead();
  }
  const payload: unknown = await reply.json().catch(() => { throw new IncompleteFeePlanRead(); });
  const checked = feePlanSchema.safeParse(payload);
  if (!checked.success) throw new IncompleteFeePlanRead();
  if (checked.data.plan.id !== id) throw new Error('Unexpected fee plan');
  return checked.data;
}
export async function createFeePlan(token: string, school: string, fields: z.output<typeof newFeePlanInput>, precision: number) {
  const result = await response(base(school), token, fields, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  const created = feePlanSchema.parse(await result.json());
  if (created.plan.published || created.plan.revision !== 0 || created.plan.currencyMinorDigits !== precision ||
      created.plan.currency !== fields.currency || created.plan.yearId !== fields.yearId || created.plan.classId !== fields.classId)
    throw new Error('Unexpected fee plan creation');
  return created;
}
export async function publishFeePlan(token: string, school: string, id: string, body: z.output<typeof feePublicationInput>) {
  const result = await response(item(school, id) + '/publication', token, body, 'PUT');
  const value = feePlanSchema.parse(await result.json());
  if (value.plan.id !== id || value.plan.published !== body.published || value.plan.revision !== body.expectedRevision + 1)
    throw new Error('Unexpected fee plan publication');
  return value;
}
