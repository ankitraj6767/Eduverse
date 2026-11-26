import { z } from 'zod';

export const FEES_READ = 'fees.read';
export const FEES_MANAGE = 'fees.manage';
export const FEE_PAGE_SIZE = 24;
const MAX_MINOR = 10_000_000_000;
const code = z.string().regex(/^[A-Z]{3}$/);
const digits = z.number().int().min(0).max(3);
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const label = z.string().trim().min(1).max(100);
export const feeCurrencySchema = z.object({ code, currencyMinorDigits: digits });
export type FeeCurrency = z.output<typeof feeCurrencySchema>;
export const feeSummarySchema = z.object({
  id: z.uuid(), yearId: z.uuid(), classId: z.uuid().nullable(), label,
  currency: code, currencyMinorDigits: digits, published: z.boolean(), revision,
});
export type FeeSummary = z.output<typeof feeSummarySchema>;
const feeLine = z.object({ label, amountMinor: z.number().int().min(1).max(MAX_MINOR), dueOn: z.iso.date() });
export const feePlanSchema = z.object({
  plan: feeSummarySchema, lines: z.array(feeLine).min(1).max(20),
  totalMinor: z.number().int().min(1).max(20 * MAX_MINOR),
}).refine(({ lines, totalMinor }) => lines.reduce((sum, line) => sum + line.amountMinor, 0) === totalMinor);
export const newFeePlanDraft = z.object({
  yearId: z.uuid(), classId: z.union([z.uuid(), z.literal('')]), label, currency: code,
  lines: z.array(z.object({ label, amount: z.string().trim().min(1).max(24), dueOn: z.iso.date() })).min(1).max(20),
});
export const newFeePlanInput = z.object({
  yearId: z.uuid(), classId: z.uuid().nullable(), label, currency: code, lines: z.array(feeLine).min(1).max(20),
});
export const feePublicationInput = z.object({
  published: z.boolean(),
  expectedRevision: z.string().regex(/^(?:0|[1-9][0-9]{0,15})$/).transform(Number)
    .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1)),
});

export function parseMinorAmount(text: string, precision: number): number | undefined {
  if (!digits.safeParse(precision).success) return undefined;
  const raw = text.trim();
  if (raw.length > 24 || !/^\d+(?:\.\d+)?$/.test(raw)) return undefined;
  const [whole, fraction = ''] = raw.split('.');
  if (fraction.length > precision) return undefined;
  const minor = BigInt(whole) * (10n ** BigInt(precision)) + BigInt(fraction.padEnd(precision, '0') || '0');
  return minor > 0n && minor <= BigInt(MAX_MINOR) ? Number(minor) : undefined;
}
export function showMinorAmount(amount: number, precision: number, currency: string) {
  const minor = BigInt(amount);
  const power = 10n ** BigInt(precision);
  return currency + ' ' + (minor / power).toLocaleString('en-US') +
    (precision ? '.' + (minor % power).toString().padStart(precision, '0') : '');
}
