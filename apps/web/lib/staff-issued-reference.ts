import 'server-only';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { response } from './api';
import { feeInvoiceSchema } from './fee-invoice-contracts';

const uuid = z.uuid();
const prefix = (school: string) => '/api/v1/schools/' + uuid.parse(school) + '/fee-invoices';
const clock = z.iso.datetime({ offset: true });
export const issuedReferenceInput = z.string().max(40)
  .regex(/^ *[Ff][Ee][Ee]-[0-9A-Fa-f]{32} *(?![\s\S])/)
  .transform((value) => value.trim().toUpperCase());
const locator = z.strictObject({ id: uuid, planId: uuid, issuedAt: clock });
export const issuedReferenceProof = locator.extend({ referenceHash: z.string().regex(/^[a-f0-9]{64}$/) });
export type IssuedReferenceProof = z.output<typeof issuedReferenceProof>;

export function referenceDigest(value: string) {
  return createHash('sha256').update(value).digest('hex');
}
const knownCacheDirectives = new Set(['no-store', 'no-cache', 'max-age=0', 'must-revalidate']);
async function wholePrivateJson(res: Response): Promise<unknown> {
  const directives = res.headers.get('Cache-Control')?.split(',').map((value) => value.trim().toLowerCase()) ?? [];
  if (res.status !== 200 || res.headers.has('Content-Range') ||
      res.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json' ||
      !directives.includes('no-store') || !directives.every((value) => knownCacheDirectives.has(value))) {
    void res.body?.cancel().catch(() => {});
    throw new Error('Issued invoice proof was incomplete');
  }
  return res.json();
}
export async function locateIssuedReference(token: string, school: string, reference: string) {
  return locator.parse(await wholePrivateJson(await response(prefix(school) + '/issued/reference-lookup', token, { reference }, 'POST')));
}
export async function verifyIssuedReference(token: string, school: string, expected: IssuedReferenceProof) {
  const { invoice } = feeInvoiceSchema.parse(await wholePrivateJson(
    await response(prefix(school) + '/' + uuid.parse(expected.id), token)));
  if (invoice.id !== expected.id || invoice.planId !== expected.planId || invoice.state !== 'ISSUED' ||
      invoice.issuedAt !== expected.issuedAt || referenceDigest(invoice.reference) !== expected.referenceHash)
    throw new Error('Issued invoice reference could not be verified');
}
