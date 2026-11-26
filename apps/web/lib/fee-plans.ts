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
export async function feePlan(token: string, school: string, id: string) {
  const value = feePlanSchema.parse(await (await response(item(school, id), token)).json());
  if (value.plan.id !== id) throw new Error('Unexpected fee plan');
  return value;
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
