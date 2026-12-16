import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView } from '../../../../../lib/academic-view';
import { ApiError, response } from '../../../../../lib/api';
import { staffLibraryInventorySummaryApiPath, verifiedStaffLibraryInventorySummary } from '../../../../../lib/staff-library-inventory-summary';
import { librarySearchParams, staffLibraryTitleStates } from '../../../../../lib/staff-library-contracts';
import { HomeworkFrame } from '../../homework/frame';
import { RevalidatePrivatePage } from '../../my-report-cards/print-controls';
import { libraryAccess } from '../access';

export const metadata: Metadata = {
  title: 'Library inventory summary', robots: { index: false, follow: false }, referrer: 'no-referrer',
};
export const dynamic = 'force-dynamic';

export default async function StaffLibraryInventorySummaryPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  if (Object.keys(await searchParams).length > 0) notFound();
  const { token, school, base } = await libraryAccess((await params).schoolId);

  const read = async () => verifiedStaffLibraryInventorySummary(
    await response(staffLibraryInventorySummaryApiPath(school.id), token),
  );
  const summary = await academicView(read().catch((cause: unknown) => {
    if (cause instanceof ApiError && [401, 403, 404].includes(cause.status)) throw cause;
    return null;
  }));

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="School inventory" title="Library inventory summary">
    <RevalidatePrivatePage />
    <p><a href={base}>Back to library catalogue</a></p>
    {summary ? <section className="panel" aria-labelledby="recorded-inventory-heading">
      <h2 id="recorded-inventory-heading">Recorded inventory</h2>
      <p>These counts cover the whole school and do not use catalogue filters. Active copies are recorded as active, not necessarily available to borrow.</p>
      <dl>
        <div><dt>Draft titles</dt><dd>{summary.draftTitles}</dd></div>
        <div><dt>Published titles</dt><dd>{summary.publishedTitles}</dd></div>
        <div><dt>Archived titles</dt><dd>{summary.archivedTitles}</dd></div>
        <div><dt>Active physical copies</dt><dd>{summary.activeCopies}</dd></div>
        <div><dt>Retired physical copies</dt><dd>{summary.retiredCopies}</dd></div>
      </dl>
      <nav className="pagination" aria-label="Browse inventory titles by state">
        {staffLibraryTitleStates.map(state => <a key={state} className="button secondary"
          href={base + '?' + librarySearchParams({ state })}>Browse {state.toLowerCase()} titles</a>)}
      </nav>
      <p className="hint">The catalogue shows current records, which may have changed since these counts were read.</p>
    </section> : <section className="panel" aria-labelledby="inventory-summary-unavailable">
      <h2 id="inventory-summary-unavailable">Inventory summary unavailable</h2>
      <p role="status">The counts could not be verified. No counts are shown.</p>
      <a className="button secondary" href={base + '/inventory-summary'}>Check this inventory summary again</a>
    </section>}
  </HomeworkFrame>;
}
