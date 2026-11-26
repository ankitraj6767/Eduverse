'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { academicYears, academicClasses, ApiError, memberships } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { ACADEMICS_READ, schoolIdSchema } from '../../../../lib/contracts';
import { createFeePlan, feeCurrencies, publishFeePlan } from '../../../../lib/fee-plans';
import { FEES_MANAGE, feePublicationInput, newFeePlanDraft, parseMinorAmount, type FeeSummary } from '../../../../lib/fee-plan-contracts';

export type FeeState = { kind: 'idle' | 'error' | 'success' | 'conflict'; message?: string; saved?: FeeSummary };
const fail = (message: string): FeeState => ({ kind: 'error', message });

async function authorize(rawSchool: string) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: fail('Request not permitted.') };
  const id = schoolIdSchema.safeParse(rawSchool);
  if (!id.success) return { error: fail('School workspace not available.') };
  const token = await sessionToken();
  if (!token) return { error: fail('Sign in again before making this change.') };
  const school = (await memberships(token)).find(({ id: schoolId }) => schoolId === id.data);
  if (!school?.permissions.includes(FEES_MANAGE)) return { error: fail('You do not have permission to manage this fee plan.') };
  return { school, token };
}

function responseError(cause: unknown, publication: boolean): FeeState {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return fail('Check the currency, installment amounts and dates within the selected year.');
    if (cause.status === 401) return fail('Sign in again before making this change.');
    if (cause.status === 403) return fail('You do not have permission to manage this fee plan.');
    if (cause.status === 404) return fail('The fee plan, academic year or class is not available in this school.');
    if (cause.status === 409) return publication ? { kind: 'conflict',
      message: 'Someone changed this plan’s publication. Your change was not saved. Reload before trying again.' } :
      fail('A fee plan with that label already exists for this academic year.');
  }
  return fail('We could not confirm the change. Reload the fee plan list before trying again.');
}

export async function saveFeeDraft(rawSchool: string, draft: unknown, confirmed: boolean): Promise<FeeState> {
  let destination: string;
  try {
    const auth = await authorize(rawSchool);
    if (auth.error) return auth.error;
    if (confirmed !== true) return fail('Confirm the immutable draft before creating it.');
    const checked = newFeePlanDraft.safeParse(draft);
    if (!checked.success) return fail('Enter the plan name, year, currency and 1 to 20 complete installments.');
    const fields = checked.data;
    const schoolId = auth.school.id;
    const choices = await feeCurrencies(auth.token, schoolId);
    const currency = choices.find(({ code }) => code === fields.currency);
    if (!currency) return fail('Select a currency available in this school.');
    if (auth.school.permissions.includes(ACADEMICS_READ)) {
      const year = (await academicYears(auth.token, schoolId)).find(({ id }) => id === fields.yearId);
      if (!year) return fail('Select an academic year from this school.');
      if (fields.classId && !(await academicClasses(auth.token, schoolId, year.id)).some(({ id }) => id === fields.classId))
        return fail('Select a class in this academic year.');
      if (fields.lines.some(({ dueOn }) => dueOn < year.startsOn || dueOn > year.endsOn))
        return fail('Installment dates must be within the selected academic year.');
    }
    const lines = [];
    for (const [index, row] of fields.lines.entries()) {
      const amountMinor = parseMinorAmount(row.amount, currency.currencyMinorDigits);
      if (amountMinor === undefined) return fail('Installment ' + (index + 1) + ' needs a positive amount with no more than ' +
        currency.currencyMinorDigits + ' decimal places and within the allowed range.');
      lines.push({ label: row.label, dueOn: row.dueOn, amountMinor });
    }
    const created = await createFeePlan(auth.token, schoolId, {
      yearId: fields.yearId, classId: fields.classId || null, label: fields.label, currency: fields.currency, lines,
    }, currency.currencyMinorDigits);
    const base = '/workspace/' + schoolId + '/fees';
    revalidatePath(base);
    destination = base + '/' + created.plan.id;
  } catch (cause) { return responseError(cause, false); }
  redirect(destination);
}

export async function saveFeePublication(rawSchool: string, id: string, next: boolean, form: FormData): Promise<FeeState> {
  try {
    const auth = await authorize(rawSchool);
    if (auth.error) return auth.error;
    if (!schoolIdSchema.safeParse(id).success) return fail('Fee plan not available.');
    if (form.get('confirm') !== 'on') return fail('Confirm the publication change before saving.');
    const data = feePublicationInput.safeParse({ published: next, expectedRevision: form.get('expectedRevision') });
    if (!data.success) return fail('Reload this fee plan before trying again.');
    const result = await publishFeePlan(auth.token, auth.school.id, id, data.data);
    const base = '/workspace/' + auth.school.id + '/fees';
    revalidatePath(base);
    revalidatePath(base + '/' + id);
    return { kind: 'success', message: result.plan.published ? 'Fee plan published for staff use. No charges were issued.' :
      'Fee plan publication closed. No payments or charges were changed.', saved: result.plan };
  } catch (cause) { return responseError(cause, true); }
}
