import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../../../lib/academic-view';
import { key } from '../../../../../../../lib/auth';
import { ApiError } from '../../../../../../../lib/api';
import { canPreviewPlacementReport, openPlacementReport } from '../../../../../../../lib/placement-report-preview';
import { checkReportCardDraftVersion, IncompleteDraftResponse, reportCardContext, reportCardDraft } from '../../../../../../../lib/report-card-draft-api';
import { REPORT_CARD_APPROVE, REPORT_CARD_DRAFT, reportCardDraftQuery, reportCardDraftUrl, reportCardScopeSchema } from '../../../../../../../lib/report-card-draft-contracts';
import { draftRosterSource, draftRosterSourceForTerm, reportCardDiscoveryUrl, withDraftRosterSource } from '../../../../../../../lib/report-card-discovery-contracts';
import { reportCardReviewUrl } from '../../../../../../../lib/report-card-review-contracts';
import { canReviewReleasedReportSources, releasedReportReviewPath } from '../../../../../../../lib/report-card-source-review-contracts';
import { openReportSourceReview } from '../../../../../../../lib/report-card-source-review-ticket';
import { IncompleteReportTemplate, reportTemplate, reportTemplates } from '../../../../../../../lib/report-template-api';
import { REPORT_TEMPLATE_CONFIGURE, REPORT_TEMPLATE_PAGE, reportTemplateUrl } from '../../../../../../../lib/report-template-contracts';
import { HomeworkFrame } from '../../../../homework/frame';
import { ReportDraftForm } from './form';
import { ReportDraftSnapshot } from './snapshot';
import styles from './draft.module.css';

export const metadata: Metadata = { title: 'Report card draft', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

function templateChoiceIdentity(label: string, version: number) {
  return JSON.stringify([label.normalize('NFC').replace(/\s+/gu, ' ').toLowerCase(), version]);
}

export default async function ReportCardComposer({ params, searchParams }: {
  params: Promise<{ schoolId: string; yearId: string; termId: string; studentId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const parsedScope = reportCardScopeSchema.safeParse(await params);
  const raw = await searchParams;
  const parsed = reportCardDraftQuery.safeParse(raw);
  if (!parsedScope.success || !parsed.success) notFound();
  const scope = parsedScope.data;
  const { version, check, template, after } = parsed.data;
  if (version !== undefined && (template || after)) notFound();
  if (check && (version === undefined || raw.fromReleasedSource !== undefined)) notFound();
  const { school, token } = await signedSchool(scope.schoolId);
  if (!school.permissions.includes(REPORT_CARD_DRAFT)) notFound();
  // This ticket constrains a deliberate handoff; it never grants report access.
  let placementEntry: { classId: string; ticket: string } | undefined;
  if (raw.reportPlacement !== undefined) {
    if (typeof raw.reportPlacement !== 'string' || Object.keys(raw).some(name => name !== 'reportPlacement') ||
        !canPreviewPlacementReport(school.permissions)) notFound();
    const placement = await openPlacementReport(key(), token, school.id, raw.reportPlacement);
    if (!placement || placement.year !== scope.yearId || placement.student !== scope.studentId) notFound();
    placementEntry = { classId: placement.classId, ticket: raw.reportPlacement };
  }
  const sourceTicket = version !== undefined && typeof raw.fromReleasedSource === 'string' &&
    canReviewReleasedReportSources(school.permissions) ? raw.fromReleasedSource : undefined;
  // A missing draft response does not prove a valid student/term; verify it separately.
  const target = await academicView(reportCardContext(token, scope)).catch((error: unknown) => {
    if (error instanceof IncompleteDraftResponse ||
        (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  });
  if (!target) {
    // A valid term-bound return hint may carry through a retry, but it does
    // not identify the authorized classroom until a fresh context is read.
    const origin = draftRosterSourceForTerm(raw, scope.termId);
    let retry = withDraftRosterSource(reportCardDraftUrl(scope, { version, template, after, check: check ? true : undefined }), origin);
    if (placementEntry) retry += '?' + new URLSearchParams({ reportPlacement: placementEntry.ticket });
    const originalRelease = sourceTicket ? await openReportSourceReview(key(), token, scope, sourceTicket) : null;
    if (sourceTicket && originalRelease?.version === version) {
      retry += (retry.includes('?') ? '&' : '?') + new URLSearchParams({ fromReleasedSource: sourceTicket });
    }
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting"
      title="Report draft context temporarily unavailable">
      <section className={'panel ' + styles.panel} aria-labelledby="draft-context-unavailable">
        <h2 id="draft-context-unavailable">Could not verify the exact student and term</h2>
        <p role="status">No draft details are shown. Nothing was opened or changed.</p>
        <a className="button secondary" href={retry}>Retry this exact draft context</a>
      </section>
    </HomeworkFrame>;
  }
  // The existing authorized context is current; do not carry an old class into a different draft.
  if (placementEntry && target.classId !== placementEntry.classId) notFound();
  const source = draftRosterSource(raw, scope.termId, target.classId);
  const back = reportCardDiscoveryUrl(school.id, source);
  const draftUrl = (query?: Parameters<typeof reportCardDraftUrl>[1]) => withDraftRosterSource(reportCardDraftUrl(scope, query), source);
  if (check && version !== undefined) {
    const recorded = await academicView(checkReportCardDraftVersion(token, scope, version));
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Check private draft version">
      <section className={'panel ' + styles.panel} aria-labelledby="draft-version-check">
        <h2 id="draft-version-check">Draft version {version}</h2>
        <p role="status">{recorded.kind === 'recorded' ?
          'This exact version is recorded. It does not confirm that your request saved it.' :
          recorded.kind === 'not-returned' ? 'This exact version was not returned. That does not confirm the save failed.' :
          'This exact version could not be checked. That does not confirm the save failed.'}</p>
        <p className="hint">Nothing was retried. A newer draft does not confirm this save.</p>
        <p><Link className="button secondary" href={draftUrl()} prefetch={false}>Open latest draft</Link></p>
        {recorded.kind !== 'recorded' && <p><a className="text-link" href={draftUrl({ version, check: true })}>Check this exact version again</a></p>}
        <p><Link className="text-link" href={back} prefetch={false}>{source ? 'Back to class report roster' : 'Back to report card drafts'}</Link></p>
      </section>
      {recorded.kind === 'recorded' && <ReportDraftSnapshot draft={recorded.draft} />}
    </HomeworkFrame>;
  }
  const draft = await academicView(reportCardDraft(token, scope, version));
  if (version !== undefined && !draft) notFound();
  const sourceSelection = sourceTicket ? await openReportSourceReview(key(), token, scope, sourceTicket) : null;
  // Navigation only; the destination independently checks its current release pointer.
  const releasedSourceBack = sourceTicket && sourceSelection && sourceSelection.version === draft?.version
    ? releasedReportReviewPath(scope, sourceTicket) : null;
  const selectedTemplate = version === undefined ? template ?? draft?.templateId : undefined;
  const [options, chosen] = version === undefined ? await Promise.all([
    academicView(reportTemplates(token, school.id, after)),
    selectedTemplate ? academicView(reportTemplate(token, school.id, selectedTemplate, true)).catch((error: unknown) => {
      // The catalog and draft are independently verified. Keep those reads
      // usable, but never open the editor without the exact template preview.
      if (error instanceof IncompleteReportTemplate ||
          (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }) : Promise.resolve(undefined),
  ]) : [[], undefined] as const;
  const visible = options.slice(0, REPORT_TEMPLATE_PAGE);
  const last = visible.at(-1);
  const duplicateChoices = new Set<string>();
  const seenChoices = new Set<string>();
  for (const { label, version } of visible) {
    const identity = templateChoiceIdentity(label, version);
    if (seenChoices.has(identity)) duplicateChoices.add(identity);
    seenChoices.add(identity);
  }
  const canWritePrincipal = school.permissions.includes(REPORT_CARD_APPROVE);
  const needsFirstTemplate = version === undefined && !draft && !after && !selectedTemplate && options.length === 0;
  const canConfigureTemplates = school.permissions.includes(REPORT_TEMPLATE_CONFIGURE);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Report card draft">
    <p><Link className="text-link" href={releasedSourceBack ?? back} prefetch={false}>
      {releasedSourceBack ? 'Back to released report source review' : source ? 'Back to class report roster' : 'Back to report card drafts'}</Link></p>
    {version === undefined ? <>
      <p className="lead">{target.studentName} · {target.classLabel} · Section {target.section} · {target.termLabel}</p>
      <p className="hint">Term dates: <time dateTime={target.startsOn}>{target.startsOn}</time> to <time dateTime={target.endsOn}>{target.endsOn}</time></p>
      <p><a className="text-link" href={reportCardDraftUrl(scope)+'/current-check'}>Check current private draft record</a></p>
    </> : <p className="lead">Read-only saved draft. The details below are as recorded in this version.</p>}
    <div className={styles.layout}>
      {draft ? <>
        <ReportDraftSnapshot draft={draft} />
        <nav className="pagination" aria-label="Report draft versions">
          {version !== undefined && <Link className="button secondary" href={draftUrl()} prefetch={false}>Back to latest draft</Link>}
          {version === undefined && <Link className="button secondary" href={withDraftRosterSource(reportCardReviewUrl(scope), source)} prefetch={false}>Review saved report card</Link>}
          {version === undefined && <Link className="button secondary" href={draftUrl({ version: draft.version })}
            prefetch={false}>Open exact draft version {draft.version}</Link>}
          {draft.version > 1 && <Link className="button secondary"
            href={draftUrl({ version: draft.version - 1 })} prefetch={false}>Earlier draft version</Link>}
        </nav>
      </> : <section className={'panel ' + styles.panel}><h2>No private draft yet</h2>
        <p className="hint">{needsFirstTemplate ? 'This student’s first draft requires a report card template.' :
          'Choose an exact template to prepare the first version.'}</p>
      </section>}
      {version === undefined && <div className={styles.layout + ' ' + styles.columns}>
        <section className={'panel ' + styles.panel} aria-labelledby="draft-template-heading">
          <h2 id="draft-template-heading">Choose a template</h2>
          <p className="hint">Choosing a template does not change the saved draft.</p>
          {needsFirstTemplate ? <>
            <p>No report card templates are set up for this school.</p>
            {canConfigureTemplates ?
              <Link className="button secondary" href={reportTemplateUrl(school.id)} prefetch={false}>Set up the first report card template</Link> :
              <p className="hint">Ask staff who manage report card templates to set one up, then reopen this draft.</p>}
          </> : visible.length ? <ul className={styles.list}>{visible.map((item) => {
            const ambiguous = duplicateChoices.has(templateChoiceIdentity(item.label, item.version));
            const choiceLabel = 'Choose ' + item.label + ' version ' + item.version +
              (ambiguous ? ', template key ' + item.key : '');
            return <li key={item.id} className={styles.item}>
              <strong>{item.label}</strong><p className="hint">Template version {item.version}</p>
              {ambiguous && <p className="hint">Template key: <code>{item.key}</code></p>}
              {chosen?.id === item.id ? <p>Selected</p> : <Link className="text-link" href={draftUrl({ template: item.id, after })} prefetch={false}
                aria-label={choiceLabel}>Choose this version</Link>}
            </li>;
          })}</ul> : <p className="hint">No templates on this page.</p>}
          {(after || (last && options.length > REPORT_TEMPLATE_PAGE)) && <nav className="pagination" aria-label="Template pages">
            {after && <Link className="button secondary" href={draftUrl({ template })} prefetch={false}>First page</Link>}
            {last && options.length > REPORT_TEMPLATE_PAGE && <Link className="button secondary"
              href={draftUrl({ template, after: last.id })} prefetch={false}>Next page</Link>}
          </nav>}
        </section>
        {chosen === null && <section className={'panel ' + styles.panel} aria-labelledby="template-preview-unavailable">
          <h2 id="template-preview-unavailable">Selected template preview unavailable</h2>
          <p id="template-preview-retry-detail" role="status">We could not verify this exact template. The draft editor is closed until the preview is verified.</p>
          <a className="button secondary" href={draftUrl({ template: selectedTemplate, after })} aria-describedby="template-preview-retry-detail">Retry selected template</a>
        </section>}
        {chosen && <ReportDraftForm key={chosen.id}
          scope={scope} draft={draft} template={chosen} canWritePrincipal={canWritePrincipal} rosterSource={source} />}
      </div>}
    </div>
  </HomeworkFrame>;
}
