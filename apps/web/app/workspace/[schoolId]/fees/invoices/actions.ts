'use server';

import { headers } from 'next/headers';
import { revalidatePath } from 'next/cache';
import { redirect } from 'next/navigation';
import { ApiError, memberships } from '../../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../../lib/auth';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { draftRevisionSchema, FEES_ISSUE, issueRevisionSchema, type InvoiceSummary } from '../../../../../lib/fee-invoice-contracts';
import { draftInvoice, issueInvoice } from '../../../../../lib/fee-invoices';
import { FEES_READ } from '../../../../../lib/fee-plan-contracts';
import {invoicePair,type InvoicePair,type InvoicePairObservation} from '../../../../../lib/staff-fee-invoice-pair-contracts';
import {observeInvoicePair} from '../../../../../lib/staff-fee-invoice-pair-api';

export type InvoiceState = { kind: 'idle' | 'success' | 'error' | 'conflict' | 'unconfirmed'; message?: string; saved?: InvoiceSummary; pair?: InvoicePair };
const fail = (message: string): InvoiceState => ({ kind: 'error', message });

async function authorize(raw: string) {
  if ((await headers()).get('origin') !== appOrigin()) return { error: fail('Request not permitted.') };
  const id = schoolIdSchema.safeParse(raw);
  if (!id.success) return { error: fail('This school workspace is not available.') };
  const token = await sessionToken();
  if (!token) return { error: fail('Sign in again before making this change.') };
  const school = (await memberships(token)).find((item) => item.id === id.data);
  if (!school || ![FEES_READ, FEES_ISSUE].every((permission) => school.permissions.includes(permission)))
    return { error: fail('You do not have permission to change this invoice.') };
  return { schoolId: school.id, token };
}
function errors(cause: unknown, mode: 'draft' | 'issue'): InvoiceState {
  if (cause instanceof ApiError) {
    if (cause.status === 400) return fail('Check the selected plan or invoice and reload before trying again.');
    if (cause.status === 401) return fail('Sign in again before making this change.');
    if (cause.status === 403) return fail('You do not have permission to change this invoice.');
    if (cause.status === 404) return fail('The fee plan or invoice is not available in this school.');
    if (cause.status === 409) return { kind: 'conflict', message: mode === 'draft' ?
      'The fee plan changed. Reload the plan before generating a draft.' :
      'This invoice was already issued or changed. Reload the current record before trying again.' };
    if (cause.status === 422 && mode === 'draft') return fail('The plan must be published and the student must have a placement in its academic year and class.');
  }
  return fail('We could not confirm the change. Check the invoice list before trying again.');
}

export async function generateDraft(rawSchool: string, rawPlan: string, form: FormData): Promise<InvoiceState> {
  let destination: string;
  let dispatched:InvoicePair|undefined;
  try {
    const auth = await authorize(rawSchool);
    if (auth.error) return auth.error;
    if (form.get('confirm') !== 'on') return fail('Confirm the selected student and fee plan.');
    const plan = schoolIdSchema.safeParse(rawPlan);
    const student = schoolIdSchema.safeParse(form.get('studentId'));
    const revision = draftRevisionSchema.safeParse(form.get('expectedPlanRevision'));
    if (!plan.success || !student.success || !revision.success) return fail('Choose a valid student and fee plan.');
    const exact=invoicePair.safeParse({schoolId:auth.schoolId.toLowerCase(),planId:plan.data.toLowerCase(),studentId:student.data.toLowerCase()});
    if(!exact.success)return fail('Choose a valid exact student and fee plan.');
    dispatched=exact.data;
    const result = await draftInvoice(auth.token, auth.schoolId, plan.data, student.data, revision.data);
    const base = '/workspace/' + auth.schoolId + '/fees/invoices';
    revalidatePath(base);
    destination = base + '/' + result.invoice.id;
  } catch (cause) {
    if(dispatched&&!(cause instanceof ApiError&&[400,401,403,404,409,422].includes(cause.status)))
      return {kind:'unconfirmed',pair:dispatched,message:'The draft response could not be confirmed. Do not submit it again. Check this exact selected invoice pair only.'};
    return errors(cause, 'draft');
  }
  redirect(destination);
}

export async function checkDraftPair(raw:unknown):Promise<InvoicePairObservation>{
  try{
    const pair=invoicePair.safeParse(raw);
    if(!pair.success||(await headers()).get('origin')!==appOrigin())return {kind:'unavailable'};
    const token=await sessionToken();if(!token)return {kind:'unavailable'};
    return await observeInvoicePair(token,pair.data);
  }catch{return {kind:'unavailable'};}
}

export async function issueDraft(rawSchool: string, rawInvoice: string, form: FormData): Promise<InvoiceState> {
  try {
    const auth = await authorize(rawSchool);
    if (auth.error) return auth.error;
    if (form.get('confirm') !== 'on') return fail('Confirm that this invoice will become visible to linked guardians.');
    const id = schoolIdSchema.safeParse(rawInvoice);
    const revision = issueRevisionSchema.safeParse(form.get('expectedRevision'));
    if (!id.success || !revision.success) return fail('Reload the invoice before issuing it.');
    const result = await issueInvoice(auth.token, auth.schoolId, id.data, revision.data);
    const base = '/workspace/' + auth.schoolId + '/fees/invoices';
    revalidatePath(base);
    revalidatePath(base + '/' + id.data);
    revalidatePath('/workspace/' + auth.schoolId + '/my-invoices');
    return { kind: 'success', message: 'Invoice issued in the linked family portal. No notices were sent and no payment was charged.', saved: result.invoice };
  } catch (cause) { return errors(cause, 'issue'); }
}
