import { z } from 'zod';

export const FEES_ISSUE = 'fees.issue';
export const INVOICE_PAGE_SIZE = 24;
const id = z.uuid();
const clock = z.iso.datetime({ offset: true });
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const totals = z.number().int().min(1).max(200_000_000_000);
const base = z.object({
  id, reference: z.string().min(1).max(40),
  currency: z.string().regex(/^[A-Z]{3}$/),
  currencyMinorDigits: z.number().int().min(0).max(3),
});
const line = z.object({ label: z.string().min(1).max(100), amountMinor: z.number().int().min(1).max(10_000_000_000), dueOn: z.iso.date() });
const lines = z.array(line).min(1).max(20);
const invoiceCore = base.extend({ planId: id, studentId: id, createdAt: clock, revision });
export const invoiceSummarySchema = z.union([
  invoiceCore.extend({ state: z.literal('DRAFT'), issuedAt: z.null() }),
  invoiceCore.extend({ state: z.literal('ISSUED'), issuedAt: clock }),
]);
export const feeInvoiceSchema = z.object({ invoice: invoiceSummarySchema, lines, totalMinor: totals })
  .refine((row) => row.lines.reduce((sum, item) => sum + item.amountMinor, 0) === row.totalMinor);
export const familyInvoiceSummarySchema = base.extend({ studentName: z.string().min(1).max(160), issuedAt: clock, totalMinor: totals });
export const familyInvoiceSchema = z.object({ invoice: familyInvoiceSummarySchema, lines })
  .refine((row) => row.lines.reduce((sum, item) => sum + item.amountMinor, 0) === row.invoice.totalMinor);
const numericRevision = z.string().regex(/^(?:0|[1-9]\d{0,15})$/).transform(Number);
export const draftRevisionSchema = numericRevision.pipe(revision);
export const issueRevisionSchema = numericRevision.pipe(revision.max(Number.MAX_SAFE_INTEGER - 1));
export type InvoiceSummary = z.output<typeof invoiceSummarySchema>;
