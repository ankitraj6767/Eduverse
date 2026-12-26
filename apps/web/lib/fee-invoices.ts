import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { completeFamilyReceiptPoint } from './family-receipt-point';
import { familyInvoiceSchema, familyInvoiceSummarySchema, feeInvoiceSchema, INVOICE_PAGE_SIZE, invoiceSummarySchema } from './fee-invoice-contracts';

const school = (id: string) => '/api/v1/schools/' + z.uuid().parse(id);
const staffBase = (schoolId: string) => school(schoolId) + '/fee-invoices';
const familyBase = (schoolId: string) => school(schoolId) + '/my-fee-invoices';
const item = (root: string, id: string) => root + '/' + z.uuid().parse(id);
const page = (after?: string) => '?' + new URLSearchParams({ limit: String(INVOICE_PAGE_SIZE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });

export async function staffInvoices(token: string, schoolId: string, after?: string) {
  return z.array(invoiceSummarySchema).max(INVOICE_PAGE_SIZE + 1).parse(await (await response(staffBase(schoolId) + page(after), token)).json());
}
export class IncompleteStaffInvoiceRead extends Error {
  constructor() { super('Incomplete school invoice read'); }
}

export async function staffInvoice(token: string, schoolId: string, invoiceId: string,
    { requireCompleteResponse = false }: { requireCompleteResponse?: boolean } = {}) {
  const result = await response(item(staffBase(schoolId), invoiceId), token);
  if (requireCompleteResponse && (result.status !== 200 || result.headers.has('Content-Range'))) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteStaffInvoiceRead();
  }
  const value = feeInvoiceSchema.parse(await result.json());
  if (value.invoice.id !== invoiceId) throw new Error('Unexpected invoice record');
  return value;
}
export async function draftInvoice(token: string, schoolId: string, planId: string, studentId: string, expectedPlanRevision: number) {
  const path = school(schoolId) + '/fee-plans/' + z.uuid().parse(planId) + '/draft-invoices/' + z.uuid().parse(studentId);
  const result=await response(path, token, { expectedPlanRevision }, 'PUT');
  if(result.status!==200||result.redirected||result.headers.has('Content-Range')||
    !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(result.headers.get('content-type')?.trim()??'')){
    void result.body?.cancel().catch(()=>{});throw new Error('Incomplete draft invoice acknowledgement');
  }
  const value = feeInvoiceSchema.parse(await result.json());
  if (value.invoice.planId !== planId || value.invoice.studentId !== studentId) throw new Error('Unexpected invoice draft');
  return value;
}
export async function issueInvoice(token: string, schoolId: string, invoiceId: string, expectedRevision: number) {
  const path = item(staffBase(schoolId), invoiceId) + '/issue';
  const result = await response(path, token, { expectedRevision }, 'PUT');
  const media = result.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase();
  // A queued or partial receipt cannot confirm issuance. Do not replay a write that may have committed.
  if (result.status !== 200 || result.headers.has('Content-Range') || media !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete issued invoice acknowledgement');
  }
  const value = feeInvoiceSchema.parse(await result.json());
  if (value.invoice.id !== invoiceId || value.invoice.state !== 'ISSUED' || value.invoice.revision !== expectedRevision + 1)
    throw new Error('Unexpected issued invoice');
  return value;
}
export class NonAdvancingFamilyInvoicePage extends Error {
  constructor() { super('Family invoice page is not strictly advancing'); }
}

export async function familyInvoices(token: string, schoolId: string, after?: string) {
  const result = await response(familyBase(schoolId) + page(after), token);
  // The private list and detail both require complete synchronous JSON.
  // An incomplete empty page proves neither absence nor access.
  if (!completeFamilyReceiptPoint(result)) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteFamilyInvoiceRead();
  }
  let input: unknown;
  try { input = await result.json(); }
  catch (cause) {
    if (cause instanceof SyntaxError) throw new IncompleteFamilyInvoiceRead();
    throw cause;
  }
  const parsed = z.array(familyInvoiceSummarySchema).max(INVOICE_PAGE_SIZE + 1).safeParse(input);
  if (!parsed.success) throw new IncompleteFamilyInvoiceRead();
  const rows = parsed.data;
  // PostgreSQL orders UUID bytes. Check the whole bounded page, including
  // the lookahead that controls whether the next-page link is offered.
  let previous = after?.toLowerCase();
  for (const row of rows) {
    const id = row.id.toLowerCase();
    if (previous !== undefined && id <= previous) throw new NonAdvancingFamilyInvoicePage();
    previous = id;
  }
  return rows;
}
export class IncompleteFamilyInvoiceRead extends Error {
  constructor() { super('Incomplete issued invoice proof'); }
}

export async function familyInvoice(token: string, schoolId: string, invoiceId: string,
    { requireCompleteResponse = false }: { requireCompleteResponse?: boolean } = {}) {
  const result = await response(item(familyBase(schoolId), invoiceId), token);
  if (requireCompleteResponse && !completeFamilyReceiptPoint(result)) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteFamilyInvoiceRead();
  }
  const value = familyInvoiceSchema.parse(await result.json());
  if (value.invoice.id !== invoiceId) throw new Error('Unexpected family invoice');
  return value;
}
