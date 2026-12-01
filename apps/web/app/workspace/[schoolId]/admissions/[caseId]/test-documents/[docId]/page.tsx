import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { IncompleteSyntheticDocumentAvailability, syntheticDocumentAvailability, syntheticDocuments } from '../../../../../../../lib/admission-document-content-api';
import { DOCUMENT_PAGE_SIZE, documentStates } from '../../../../../../../lib/admission-document-content-contracts';
import { ApiError } from '../../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../../lib/contracts';
import { onAdmissionError } from '../../../access';
import { syntheticCase } from '../access';
import { SyntheticUploadForm } from './upload-form';

export const metadata: Metadata = {title: 'Synthetic document slot', robots: {index: false, follow: false}};
const temporarilyUnavailable = (error: unknown) =>
  (error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
  (error instanceof DOMException && error.name === 'TimeoutError');

export default async function SyntheticSlotPage({ params, searchParams }: {
  params: Promise<{schoolId: string; caseId: string; docId: string}>;
  searchParams: Promise<{after?: string | string[]; caseListAfter?: string | string[]}>;
}) {
  const { schoolId, caseId, docId } = await params;
  const { after, caseListAfter } = await searchParams;
  const id = schoolIdSchema.safeParse(docId);
  const cursor = schoolIdSchema.optional().safeParse(after);
  const queueCursor = schoolIdSchema.optional().safeParse(caseListAfter);
  if (!id.success || !cursor.success || !queueCursor.success) notFound();
  const access = await syntheticCase(schoolId, caseId);
  const [availabilityRead, documents] = await Promise.all([
    syntheticDocumentAvailability(access.token, access.school.id, access.caseId, id.data)
      .then((value) => ({ kind: 'verified' as const, value }))
      .catch((error: unknown) => {
        if (error instanceof IncompleteSyntheticDocumentAvailability || temporarilyUnavailable(error))
          return { kind: 'unavailable' as const };
        throw error;
      }),
    syntheticDocuments(access.token, access.school.id, access.caseId, cursor.data).catch((error: unknown) => {
      // This page's title is optional; only the exact slot availability controls file actions.
      if (temporarilyUnavailable(error)) return [];
      throw error;
    }),
  ]).catch(onAdmissionError);
  const label = documents.slice(0, DOCUMENT_PAGE_SIZE).find((row) => row.id === id.data)?.label;
  // Metadata can corroborate the exact slot, but never its scanner or file eligibility.
  const availability = availabilityRead.kind === 'verified' ? availabilityRead.value : null;
  const unconfirmed = !availability && !label;
  const values = new URLSearchParams({ ...(cursor.data ? { after: cursor.data } : {}),
    ...(queueCursor.data ? { caseListAfter: queueCursor.data } : {}) });
  const suffix = values.size ? '?' + values : '';
  const slotUrl = access.documentsUrl + '/' + id.data;
  const statusUrl = slotUrl + suffix;
  return <main id="content" tabIndex={-1} className="workspace-main">
    <nav className="breadcrumb" aria-label="Breadcrumb"><Link prefetch={false} href={access.documentsUrl + suffix}>Synthetic admission documents</Link></nav>
    <p className="eyebrow">Staff only · Synthetic testing</p><h1>{unconfirmed ? 'Test document status unavailable' : label ?? 'Synthetic document slot'}</h1>
    <p><strong>Test files only.</strong> Do not use real admissions documents or personal information.</p>
    <section className="panel" aria-labelledby="document-slot-status">
      <h2 id="document-slot-status">{unconfirmed ? 'Check the requested document again' : 'Test file custody'}</h2>
      {unconfirmed ? <>
        <p id="test-document-unconfirmed" role="status">The requested test document could not be checked. No document details or file actions are shown.</p>
        <p><a href={statusUrl} aria-describedby="test-document-unconfirmed">Try checking the document again</a></p>
      </> : <>
        <dl>
          <dt>{availability?.canUpload ? 'Upload and scan at last check' : 'Upload and scan'}</dt><dd>{availability ? documentStates[availability.state] : 'Could not be verified'}</dd>
          <dt>Staff review</dt><dd>Not recorded by this synthetic tool</dd>
        </dl>
        {availability?.state === 'CLEAN' && <p className="hint">A clean scan is not a staff review or an admissions decision.</p>}
        <p className="hint">Exact slot: <code className="[overflow-wrap:anywhere]">{id.data}</code></p>
        {availability?.canUpload && <SyntheticUploadForm url={slotUrl + '/content'} docId={id.data} statusUrl={statusUrl} />}
        {!availability ? <p className="hint" role="status">Upload and download are unavailable until the file status can be checked.</p> :
          availability.canDownload ?
          <p><a className="button primary" href={slotUrl + '/content'}>Download exact clean test file</a></p> :
          <p className="hint">{availability.state === 'CLEAN'
            ? 'This slot has a clean scan verdict, but no test file is currently available to download.'
            : 'Only content with a current clean verdict can be downloaded.'} No previews or public links are provided.</p>}
        {!availability?.canUpload && <p><a href={statusUrl}>Refresh slot status</a></p>}
      </>}
    </section>
  </main>;
}
