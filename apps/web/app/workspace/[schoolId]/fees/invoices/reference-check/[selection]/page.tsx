import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { key } from '../../../../../../../lib/auth';
import { openIssuedReference } from '../../../../../../../lib/staff-issued-reference-ticket';
import { verifyIssuedReference } from '../../../../../../../lib/staff-issued-reference';
import { FeeFrame } from '../../../frame';
import { invoiceAccess } from '../../access';

export const metadata: Metadata = { title: 'Verified invoice issuance', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

export default async function IssuedReferenceCheckPage({ params }: { params: Promise<{ schoolId: string; selection: string }> }) {
  const raw = await params;
  const { school, token, base } = await invoiceAccess(raw.schoolId);
  const proof = await openIssuedReference(key(), school.id, token, raw.selection);
  if (!proof) notFound();
  let verified = false;
  try {
    await verifyIssuedReference(token, school.id, proof);
    verified = (await invoiceAccess(school.id)).token === token;
  } catch { /* The exact read could not be verified. Do not show invoice data. */ }
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Issued invoice check" detail>
    <section className="panel" aria-labelledby="issued-invoice-check">
      <h2 id="issued-invoice-check">Issued invoice check</h2>
      {verified ? <>
        <p role="status">The school has recorded this exact invoice as issued.</p>
        <p>Recorded issue time: <time dateTime={proof.issuedAt}>{proof.issuedAt}</time></p>
        <p><a className="button secondary" href={base + '/' + proof.id} referrerPolicy="no-referrer">Open the authorized invoice record</a></p>
      </> : <p role="alert">Could not verify this exact issued invoice. No invoice was shown.</p>}
      <p><a href={base}>Back to school invoices</a></p>
    </section>
  </FeeFrame>;
}
