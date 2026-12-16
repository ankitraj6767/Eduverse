import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import {
  InvalidReleasedReportDetail, InvalidReportStudentProof, releasedReport, releasedReportSummaries, reportLinkedChildren, reportOwnStudent,
} from '../../../../lib/family-report-card-api';
import { key as availabilityKey } from '../../../../lib/auth';
import type { ReportAvailabilityScope } from '../../../../lib/family-report-availability-contracts';
import { reportAvailabilitySession } from '../../../../lib/family-report-availability-session';
import { sealReportAvailability } from '../../../../lib/family-report-availability-ticket';
import {
  FAMILY_REPORT_PAGE, InvalidReleasedReportPage, familyReportQuery, familyReportUrl, matchesReleasedSummary, type FamilyReportQuery,
} from '../../../../lib/family-report-card-contracts';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { EduverseMark } from '../../../mark';
import { PrintReport, RetainedReportGuard } from './print-controls';
import { ReportAvailabilityCheck } from './availability-check';
import { ReportSheet } from './report-sheet';
import { ReportPdfButton } from './pdf-button';
import styles from './released-report.module.css';

export const metadata: Metadata = { title: 'My report cards', robots: { index: false, follow: false } };
export const dynamic = 'force-dynamic';

function optionalLink<T>(result: Promise<T>) {
  return result.catch((reason: unknown) => {
    if (reason instanceof ApiError && (reason.status === 403 || reason.status === 404)) return null;
    throw reason;
  });
}
function optionalChoice<T>(result: Promise<T>, canRecover: boolean) {
  return optionalLink(result).catch((error: unknown) => {
    if (canRecover && ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
      (error instanceof DOMException && error.name === 'TimeoutError'))) return undefined;
    throw error;
  });
}
function isTemporaryReportReadFailure(error: unknown) {
  return (error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
    (error instanceof DOMException && error.name === 'TimeoutError');
}
function Pagination({ first, next, label }: { first?: string; next?: string; label: string }) {
  if (!(first || next)) return null;
  return <nav className="pagination" aria-label={label}>
    {first && <a className="button secondary" href={first}>First page</a>}
    {next && <a className="button secondary" href={next}>Next page</a>}
  </nav>;
}

export default async function MyReportCardsPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  const decoded = familyReportQuery.safeParse(await searchParams);
  if (!decoded.success) notFound();
  const { mode, child, childAfter, report, version, after } = decoded.data;
  const exactChildSelection = mode === 'children' && child !== undefined;
  // Verify the exact link before requesting any report metadata or content.
  // With no selection, a temporary failure to confirm one role must not block a confirmed other role.
  const [own, childPage] = await academicView(Promise.all([
    mode !== 'children' ? optionalChoice(reportOwnStudent(token, school.id), !mode).catch((error: unknown) => {
      if (error instanceof InvalidReportStudentProof) return undefined;
      throw error;
    }) : null,
    mode !== 'student' ? optionalChoice(
      reportLinkedChildren(token, school.id, childAfter, mode === 'children' ? CHILD_PAGE_SIZE + 1 : 1), !child).catch((error: unknown) => {
      // An incomplete linked-child response is an upstream 502, not proof that
      // the child is absent. Keep the same selection behind a deliberate retry.
      if (exactChildSelection && ((error instanceof ApiError && [429, 502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError'))) return undefined;
      throw error;
    }) : null,
  ]));
  const ownProofUnavailable = mode === 'student' && own === undefined;
  const choicesUnavailable = !mode && (own === undefined || childPage === undefined);
  const hasReportChoice = !!own || !!childPage?.length;
  if ((!mode && !hasReportChoice && !choicesUnavailable) || (mode === 'student' && own === null) ||
      (mode === 'children' && childPage === null)) notFound();
  const children = childPage?.slice(0, CHILD_PAGE_SIZE) ?? [];
  const selectedChild = child && children.find(({ studentId }) => studentId === child);
  if (child && !selectedChild && childPage !== undefined) notFound();
  const canList = mode === 'student' ? !!own : !!selectedChild;
  const loadReportPage = () => academicView(releasedReportSummaries(token, school.id, child, after)).catch((error: unknown) => {
    if (error instanceof InvalidReleasedReportPage) return null;
    throw error;
  });
  let temporaryListFailure = false;
  const records = canList ? await loadReportPage().catch((error: unknown) => {
    // An initial temporary failure can recover only to the same guarded list.
    // Revision reconciliation below still requires a fresh matching row.
    if (isTemporaryReportReadFailure(error)) {
      temporaryListFailure = true;
      return null;
    }
    throw error;
  }) : [];
  const page = records?.slice(0, FAMILY_REPORT_PAGE) ?? [];
  const selected = report ? page.find(({ cursor }) => cursor === report) : undefined;
  if (canList && records && report && (!selected || version === undefined || version > selected.version)) notFound();
  let newerRelease = selected && version !== undefined && version < selected.version ? selected : undefined;
  let detailUnverified = false;
  let exactSelectionUnavailable = false;
  const details = selected && !newerRelease
    ? await academicView(releasedReport(token, school.id, selected, child).catch((error: unknown) => {
        if (!(error instanceof ApiError) || error.status !== 404) throw error;
        exactSelectionUnavailable = true;
        return null;
      })).catch((error: unknown) => {
        if (!(error instanceof InvalidReleasedReportDetail || isTemporaryReportReadFailure(error))) throw error;
        detailUnverified = true;
        return null;
      })
    : null;
  if (exactSelectionUnavailable && selected) {
    // Missing can also mean withdrawal, lost access, or an older backend.
    // Recovery needs positive proof from the same authorized list.
    const fresh = await loadReportPage().catch((error: unknown) => {
      // Only a replacement recheck may keep a throttled exact report in manual recovery.
      if (!(error instanceof ApiError && error.status === 429) && !isTemporaryReportReadFailure(error)) throw error;
      return undefined;
    });
    if (fresh === undefined) {
      detailUnverified = true;
    } else {
      const updated = fresh?.slice(0, FAMILY_REPORT_PAGE).find(({ cursor, yearId, termId }) =>
        cursor === selected.cursor && yearId === selected.yearId && termId === selected.termId);
      if (!updated || updated.version <= selected.version) notFound();
      newerRelease = updated;
    }
  }
  // An unexpected successful detail cannot prove a different release.
  if (details && selected && !matchesReleasedSummary(selected, details)) notFound();

  // Mint from only the existing authorized list view; no signal API is called on page load.
  const availabilityScope: ReportAvailabilityScope | null = !canList || !records || details || newerRelease || detailUnverified ? null
    : mode === 'student' ? {schoolId:school.id,mode}
    : mode === 'children' && selectedChild ? {schoolId:school.id,mode,child:selectedChild.studentId}
    : null;
  const availabilitySession = availabilityScope ? await reportAvailabilitySession() : null;
  const availabilityTicket = availabilityScope && availabilitySession?.token === token
    ? await sealReportAvailability(availabilityKey(),availabilitySession.binding,availabilityScope) : null;

  const base = familyReportUrl(school.id);
  const route = (values: FamilyReportQuery = {}) => familyReportUrl(school.id, values);
  const inMode = { mode, child, childAfter };
  const reportPage = { ...inMode, after };
  const exactPdfUrl = details && selected && mode ? base + '/pdf?' + new URLSearchParams({
    mode, report: selected.cursor, version: String(selected.version),
    ...(child ? { child } : {}), ...(childAfter ? { childAfter } : {}), ...(after ? { after } : {}),
  }) : null;
  const retryReportAfterListOutage = temporaryListFailure && report && version !== undefined
    ? route({ ...reportPage, report, version }) : undefined;
  const lastReport = page.at(-1);
  const openReportText = 'Open report card';
  const selectionDescriptionId = 'released-report-selection';
  const reportNames = page.map(({termLabel,templateLabel,version}) => openReportText + ' for ' + termLabel + ', ' + templateLabel + ', version ' + version);
  const spokenReportNames = reportNames.map((name) => name.normalize('NFC').replace(/\s+/gu,' ').toLowerCase());
  const equalReportNames = new Map<string,number>();
  for (const name of spokenReportNames) equalReportNames.set(name,(equalReportNames.get(name)??0)+1);
  const lastChild = children.at(-1);
  const chooserNames = mode === 'children' && !selectedChild ? children.map(({ displayName }) =>
    displayName.normalize('NFC').trim().replace(/\s+/gu, ' ')) : [];
  const equalChooserNames = new Map<string, number>();
  for (const name of chooserNames) {
    const spoken = name.toLowerCase();
    equalChooserNames.set(spoken, (equalChooserNames.get(spoken) ?? 0) + 1);
  }
  return <div className={'page-shell ' + styles.frame}>
    <header className={'masthead ' + styles.chrome}><a className="wordmark" href="/"><EduverseMark />Eduverse</a>
      <form action="/auth/logout" method="post"><button type="submit" className="button secondary">Sign out</button></form></header>
    <RetainedReportGuard />
    <main id="content" tabIndex={-1} className={'workspace-main ' + styles.content}>
      <nav aria-label="Breadcrumb" className={'breadcrumb ' + styles.chrome}>
        <a href="/workspace">School workspaces</a><span aria-hidden="true">/</span><a href={'/workspace/' + school.id}>{school.displayName}</a>
      </nav>
      <div className={styles.screenHeading}><p className="eyebrow">Private school portal</p><h1>My report cards</h1>
        <p className="lead">Only released report cards for this account are available here.</p></div>
      {!mode && hasReportChoice && <section className={'panel ' + styles.panel}><h2>Choose whose reports to view</h2>
        <div className={styles.controls}>
          {own && <a className="button" href={route({ mode: 'student' })}>View my report cards</a>}
          {!!childPage?.length && <a className="button secondary" href={route({ mode: 'children' })}>Choose a linked child</a>}
        </div>
      </section>}
      {choicesUnavailable && <section className={'panel ' + styles.panel} aria-labelledby="report-choices-unverified">
        <h2 id="report-choices-unverified">Could not verify all report choices</h2>
        <p role="status">Retry the choices for this school. No report was opened.</p>
        <a className="button secondary" href={base}>Retry report choices</a>
      </section>}
      {ownProofUnavailable && <section className={'panel ' + styles.panel} aria-labelledby="own-report-student-unverified">
        <h2 id="own-report-student-unverified">Could not verify your student account</h2>
        <p role="alert">No report or download was opened. Retry the same selection.</p>
        <a className="button secondary" href={route({ ...reportPage, report, version })}>Retry this selection</a>
      </section>}
      {mode === 'children' && childPage === undefined && <section className={'panel ' + styles.panel} aria-labelledby="linked-students-unverified">
        <h2 id="linked-students-unverified">Could not verify linked students</h2>
        <p role="alert">{exactChildSelection ? 'No linked student or report was opened. Retry the same selection.'
          : 'No linked student or report was opened. Retry the same linked student page.'}</p>
        <a className="button secondary" href={exactChildSelection ? route({ ...reportPage, report, version }) : route({ mode: 'children', childAfter })}>
          {exactChildSelection ? 'Retry this selection' : 'Retry this linked student page'}
        </a>
      </section>}
      {mode === 'children' && !selectedChild && childPage !== undefined && <section className={'panel ' + styles.panel}>
        <div className={styles.controls}><a className="button secondary" href={base}>Back to report choices</a></div>
        <h2>Choose a linked child</h2>
        {children.length ? <ul className="academic-list">{children.map((row, index) => {
          const name = chooserNames[index]!;
          const needsOrdinal = !name || (equalChooserNames.get(name.toLowerCase()) ?? 0) > 1;
          const pagePosition = 'linked student ' + (index + 1) + ' on this page';
          const label = 'View reports for ' + (name ? name + (needsOrdinal ? ', ' + pagePosition : '') : pagePosition);
          return <li key={row.studentId}>
            <div>{name && <strong>{row.displayName}</strong>}
              {needsOrdinal && <p className="hint">Linked student {index + 1} on this page</p>}
            </div>
            <a className="button secondary" aria-label={label} href={route({ mode, child: row.studentId, childAfter })}>View reports</a>
          </li>;
        })}</ul> : <p>No linked children are available on this page.</p>}
        <Pagination label="Linked children pages" first={childAfter && route({ mode })} next={childPage && childPage.length > CHILD_PAGE_SIZE && lastChild ?
          route({ mode, childAfter: lastChild.studentId }) : undefined} />
      </section>}
      {newerRelease && <section className={'panel ' + styles.panel} aria-labelledby="report-release-changed">
        <h2 id="report-release-changed">A newer report version is available</h2>
        <p role="status">This link does not open the current released version. Open the current report or return to this list.</p>
        <div className={styles.controls}>
          <a className="button secondary" href={route({ ...reportPage, report: newerRelease.cursor, version: newerRelease.version })}>
            Open current released report
          </a>
          <a className="button secondary" href={route(reportPage)}>Back to released reports</a>
        </div>
      </section>}
      {records === null && <section className={'panel ' + styles.panel} aria-labelledby="released-page-unverified">
        <h2 id="released-page-unverified">Could not verify this page of released reports</h2>
        <p role="alert">{retryReportAfterListOutage
          ? 'Try the same report again or reload its list. No report or download was opened.'
          : 'Reload the list for the same selection. No report or download was opened.'}</p>
        <div className={styles.controls}>
          {retryReportAfterListOutage && <a className="button secondary" href={retryReportAfterListOutage}>Retry this report</a>}
          <a className="button secondary" href={route(reportPage)}>Reload released reports</a>
        </div>
      </section>}
      {detailUnverified && <section className={'panel ' + styles.panel} aria-labelledby="released-detail-unverified">
        <h2 id="released-detail-unverified">Could not verify this released report</h2>
        <p role="alert">No report or download was opened. You can try this link again or go back to the list.</p>
        <div className={styles.controls}>
          <a className="button secondary" href={route({ ...reportPage, report, version })}>Retry this report</a>
          <a className="button secondary" href={route(reportPage)}>Back to released reports</a>
        </div>
      </section>}
      {records && canList && !details && !newerRelease && !detailUnverified && <section className={'panel ' + styles.panel}
        aria-labelledby={'released-report-list-heading ' + selectionDescriptionId}>
        <div className={styles.controls}>
          <a className="button secondary" href={mode === 'children' ? route({ mode, childAfter }) : base}>
            {mode === 'children' ? 'Choose another linked child' : 'Back to report choices'}
          </a>
        </div>
        <h2 id="released-report-list-heading">Released reports</h2>
        <p id={selectionDescriptionId} className="hint">{selectedChild ? <>Linked child: <strong>{selectedChild.displayName}</strong></> : 'Your own report cards'}</p>
        {/* A fresh authorized list has a new ticket, so any previous notice must be checked again. */}
        {availabilityTicket && <ReportAvailabilityCheck key={availabilityTicket} ticket={availabilityTicket} selectionDescriptionId={selectionDescriptionId} />}
        {page.length ? <ul className="academic-list">{page.map((row,index) => <li key={row.cursor}>
          <div><strong>{row.termLabel}</strong><p className="hint">{row.templateLabel} · Released version {row.version}</p></div>
          <a className="button secondary"
            aria-label={reportNames[index]! + ((equalReportNames.get(spokenReportNames[index]!)??0)>1 ? ', report ' + (index + 1) + ' on this page' : '')}
            href={route({ ...reportPage, report: row.cursor, version: row.version })}>{openReportText}</a>
        </li>)}</ul> : <p>No released report cards are available on this page.</p>}
        <Pagination label="Report card pages" first={after && route(inMode)} next={records.length > FAMILY_REPORT_PAGE && lastReport ?
          route({ ...inMode, after: lastReport.cursor }) : undefined} />
      </section>}
      {details && exactPdfUrl && <ReportPdfButton key={exactPdfUrl} listUrl={route(reportPage)} url={exactPdfUrl}
        controlsClassName={styles.controls}
        backControl={<a className="button secondary" href={route(reportPage)}>Back to released reports</a>}
        printControl={<PrintReport />}>
        <ReportSheet report={details} schoolName={school.displayName} />
      </ReportPdfButton>}
    </main>
  </div>;
}
