import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { syntheticDocuments } from '../../../../../../lib/admission-document-content-api';
import { DOCUMENT_PAGE_SIZE, documentStates } from '../../../../../../lib/admission-document-content-contracts';
import { ApiError } from '../../../../../../lib/api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { onAdmissionError } from '../../access';
import { syntheticCase } from './access';
import { SyntheticSlotForm } from './slot-form';

export const metadata: Metadata = {title: 'Synthetic admission documents', robots: {index: false, follow: false}};
export default async function SyntheticDocumentsPage({ params, searchParams }: {
  params: Promise<{schoolId: string; caseId: string}>;
  searchParams: Promise<{after?: string | string[]; caseListAfter?: string | string[]}>;
}) {
  const { schoolId, caseId } = await params;
  const query = await searchParams;
  const cursor = schoolIdSchema.optional().safeParse(query.after);
  const queueCursor = schoolIdSchema.optional().safeParse(query.caseListAfter);
  if (!cursor.success || !queueCursor.success) notFound();
  const after = cursor.data;
  const access = await syntheticCase(schoolId, caseId);
  const documents = await syntheticDocuments(access.token, access.school.id, access.caseId, after).catch((error: unknown) => {
    if ((error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    return onAdmissionError(error);
  });
  const rows = documents?.slice(0, DOCUMENT_PAGE_SIZE) ?? [];
  const documentPath = (path: string, pageAfter?: string) => {
    const values = new URLSearchParams();
    if (pageAfter) values.set('after', pageAfter);
    if (queueCursor.data) values.set('caseListAfter', queueCursor.data);
    return path + (values.size ? '?' + values : '');
  };
  const listUrl = documentPath(access.documentsUrl, after);
  const firstUrl = documentPath(access.documentsUrl);
  const caseUrl = documentPath(access.caseUrl);
  const labels = rows.map(({label}) => label.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase());
  const repeats = new Map<string, number>();
  for (const label of labels) repeats.set(label, (repeats.get(label) ?? 0) + 1);
  return <main id="content" tabIndex={-1} className="workspace-main">
    <nav className="breadcrumb" aria-label="Breadcrumb"><Link prefetch={false} href={caseUrl}>Admission case</Link></nav>
    <p className="eyebrow">Staff only · Synthetic testing</p><h1>Synthetic admission documents</h1>
    <p><strong>Test files only.</strong> Never add actual applications, identification, student records, or other personal information here.</p>
    <div className="academic-layout">
      <section className="panel" aria-labelledby="test-document-slots">
        <h2 id="test-document-slots">Document slots</h2>
        <p className="hint">The list shows upload and scan status, not staff review. Open an exact slot to check its available actions.</p>
        {documents === null ? <>
          <p id="test-slots-unavailable" role="status">This page of document slots could not be checked. No slots are shown, and a new slot cannot be created until the list is available.</p>
          <p><a className="button secondary" href={listUrl} aria-describedby="test-slots-unavailable">Reload this document list</a></p>
        </> : rows.length ? <ul className="academic-list">{rows.map((row, index) => {
          const sharedLabel = (repeats.get(labels[index]!) ?? 0) > 1;
          return <li key={row.id}>
            <div><Link prefetch={false} href={documentPath(access.documentsUrl + '/' + row.id, after)}>{row.label}
              {sharedLabel && <span className="hint"> · Slot {index + 1} on this page</span>}</Link>
              {sharedLabel && <p className="hint">Exact slot: <code className="[overflow-wrap:anywhere]">{row.id}</code></p>}
              <p className="hint">Upload and scan: {documentStates[row.state]}</p></div>
          </li>;
        })}</ul> : <p>No document slots on this page.</p>}
        {documents && (after || documents.length > DOCUMENT_PAGE_SIZE) && <nav aria-label="Document pages" className="workspace-tools">
          {after && <Link href={firstUrl} prefetch={false}>First page</Link>}
          {documents.length > DOCUMENT_PAGE_SIZE && <Link prefetch={false} href={documentPath(access.documentsUrl, rows.at(-1)!.id)}>Next page</Link>}
        </nav>}
      </section>
      {documents && <section className="panel" aria-labelledby="new-test-document-slot">
        <h2 id="new-test-document-slot">Create a test slot</h2>
        <p className="hint">Creating a slot does not upload a file.</p>
        <SyntheticSlotForm school={access.school.id} caseId={access.caseId} documentsUrl={firstUrl} caseListAfter={queueCursor.data} />
      </section>}
    </div>
  </main>;
}
