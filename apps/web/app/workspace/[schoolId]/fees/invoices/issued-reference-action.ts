'use server';

import { headers } from 'next/headers';
import { appOrigin, key, sessionToken } from '../../../../../lib/auth';
import { issuedReferenceInput, locateIssuedReference, referenceDigest, verifyIssuedReference } from '../../../../../lib/staff-issued-reference';
import { sealIssuedReference } from '../../../../../lib/staff-issued-reference-ticket';
import { invoiceAccess } from './access';

export type IssuedReferenceOutcome = { kind: 'unavailable' } | { kind: 'verified'; url: string };
const unavailable: IssuedReferenceOutcome = { kind: 'unavailable' };

export async function checkIssuedReference(rawSchool: string, _previous: IssuedReferenceOutcome | null, form: FormData): Promise<IssuedReferenceOutcome> {
  try {
    if ((await headers()).get('origin') !== appOrigin()) return unavailable;
    const values = form.getAll('reference');
    if (values.length !== 1) return unavailable;
    const parsed = issuedReferenceInput.safeParse(values[0]);
    if (!parsed.success) return unavailable;
    const { school, token, base } = await invoiceAccess(rawSchool);
    const located = await locateIssuedReference(token, school.id, parsed.data);
    if (await sessionToken() !== token) return unavailable;
    const proof = { ...located, referenceHash: referenceDigest(parsed.data) };
    await verifyIssuedReference(token, school.id, proof);
    if ((await invoiceAccess(school.id)).token !== token) return unavailable;
    const ticket = await sealIssuedReference(key(), school.id, token, proof);
    return await sessionToken() === token ? { kind: 'verified', url: base + '/reference-check/' + ticket } : unavailable;
  } catch {
    return unavailable;
  }
}
