import {admissionCertificateReviewPath,canReviewAdmissionCertificates,sealAdmissionCertificateReview} from '../../../../../lib/admission-certificate-review';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import type { Metadata } from 'next';
import type { ReactNode } from 'react';
import { academicPlacementPath, canOpenAcademicPlacement, sealAdmissionPlacement, sealAdmissionPlacementHistory } from '../../../../../lib/academic-placement-entry';
import { ApiError } from '../../../../../lib/api';
import {admissionGuardianHandoffPath,canUseAdmissionGuardianHandoff,sealAdmissionGuardianHandoff} from '../../../../../lib/admission-guardian-handoff';
import { admissionInvoiceReviewPath,canReviewAdmissionInvoices,sealAdmissionInvoiceReview } from '../../../../../lib/admission-invoice-review';
import { key } from '../../../../../lib/auth';
import { hasSyntheticDocuments } from '../../../../../lib/admission-document-content-api';
import { ADMISSION_DOCUMENTS_MANAGE, documentRegisterPaths, documentRegisterQuery } from '../../../../../lib/admission-document-register';
import { CASE_PAGE, enrollmentForCaseStatus, history, IncompleteAdmissionCaseReceipt, IncompleteAdmissionHistoryReceipt, IncompleteAdmissionPipelineReceipt, IncompleteEnrollmentReceipt, loadCase, pipeline } from '../../../../../lib/admissions';
import { admissionStageAnchor, outcomeLabels } from '../../../../../lib/admission-contracts';
import { admissionNextSteps } from '../../../../../lib/admission-next-steps';
import { schoolIdSchema } from '../../../../../lib/contracts';
import { canReadRecordedPlacementHistory, recordedPlacementHistoryPath } from '../../../../../lib/recorded-placement-history';
import { staffFormAnswers } from '../../../../../lib/managed-admission-forms';
import { EduverseMark } from '../../../../mark';
import { onAdmissionError, schoolForAdmissions } from '../access';
import { AdmissionUpdateForm } from '../forms';

export const metadata: Metadata = {title: 'Admission case', robots: {index: false, follow: false}};
const date = (value: string, timeStyle: 'short' | 'medium' = 'short') =>
  new Intl.DateTimeFormat('en-IN', {dateStyle: 'medium', timeStyle, timeZone: 'UTC'}).format(new Date(value)) + ' UTC';

const temporarilyUnavailable = (error: unknown) =>
  (error instanceof ApiError && error.status >= 500 && error.status <= 599) ||
  (error instanceof DOMException && error.name === 'TimeoutError');

function AdmissionCaseFrame({returnToCases, children}: {returnToCases: string; children: ReactNode}) {
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
    </header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={returnToCases}>Admissions</Link></nav>
      {children}
    </main>
  </div>;
}

export default async function AdmissionCasePage({params, searchParams}: {
  params: Promise<{schoolId: string; caseId: string}>; searchParams: Promise<{revisionAfter?: string | string[]; caseListAfter?: string | string[]; documentAfter?: string | string[]}>;
}) {
  const routing = await params;
  const id = schoolIdSchema.safeParse(routing.caseId);
  const {revisionAfter: raw, caseListAfter, documentAfter} = await searchParams;
  const returnCursor = schoolIdSchema.safeParse(caseListAfter);
  const after = raw === undefined ? -1 : (typeof raw === 'string' && /^(0|[1-9]\d{0,15})$/.test(raw) ? Number(raw) : NaN);
  if (!id.success || !Number.isSafeInteger(after)) notFound();
  const {token, school, url} = await schoolForAdmissions(routing.schoolId);
  const canReadDocuments = school.permissions.includes(ADMISSION_DOCUMENTS_MANAGE);
  // A return cursor is presentation only. The existing document route still authorizes its own read.
  const documentCursor = documentRegisterQuery.shape.after.safeParse(documentAfter);
  const returnDocumentAfter = canReadDocuments && documentCursor.success ? documentCursor.data : undefined;
  const href = url + '/' + id.data;
  const returnToCases = returnCursor.success ? url + '?' + new URLSearchParams({after: returnCursor.data}) : url;
  function historyUrl(revisionAfter?: number) {
    const params = new URLSearchParams();
    if (returnCursor.success) params.set('caseListAfter', returnCursor.data);
    if (revisionAfter !== undefined) params.set('revisionAfter', String(revisionAfter));
    if (returnDocumentAfter) params.set('documentAfter', returnDocumentAfter);
    return params.size ? href + '?' + params : href;
  }
  const record = await loadCase(token, school.id, id.data).catch((error: unknown) => {
    const retryableStatus = error instanceof ApiError && [502, 503, 504].includes(error.status);
    if (retryableStatus || error instanceof IncompleteAdmissionCaseReceipt ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    return onAdmissionError(error);
  });
  if (!record) return <AdmissionCaseFrame returnToCases={returnToCases}>
    <p className="eyebrow">Admissions</p>
    <h1>Admission case temporarily unavailable</h1>
    <p role="alert" className="alert">The selected case could not be verified. No changes were made.</p>
    <a className="button secondary" href={historyUrl(after >= 0 ? after : undefined)}>Check this admission case again</a>
  </AdmissionCaseFrame>;
  const user = new Set(school.permissions);
  const documentRegister = canReadDocuments
    ? documentRegisterPaths(school.id,record.id,{
      caseListAfter:returnCursor.success ? returnCursor.data : undefined,
      revisionAfter:after >= 0 ? String(after) : undefined,
    }).documentPage(returnDocumentAfter) : null;
  const approved = record.outcome === 'ADMITTED';
  const [workflow, historyPage, enrollmentRead, answersRead, syntheticDocumentsEnabled] = await Promise.all([
    pipeline(token, school.id, record.pipelineId, true).catch((error: unknown) => {
      if (error instanceof IncompleteAdmissionPipelineReceipt ||
          (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }),
    history(token, school.id, record.id, after).catch((error: unknown) => {
      // The current case verifies that this noninitial cursor is in range,
      // but a temporary history failure cannot corroborate its current stage.
      if (error instanceof IncompleteAdmissionHistoryReceipt) return null;
      if (after >= 0 && after < record.revision &&
          ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
            (error instanceof DOMException && error.name === 'TimeoutError'))) return null;
      throw error;
    }),
    approved && user.has('students.read') ? enrollmentForCaseStatus(token, school.id, record.id)
      .then((enrolled) => ({kind:'loaded' as const,enrolled}))
      .catch((error: unknown) => {
        if (error instanceof IncompleteEnrollmentReceipt || temporarilyUnavailable(error)) return {kind:'unavailable' as const};
        throw error;
      }) : null,
    staffFormAnswers(token, school.id, record.id)
      .then((answers) => ({kind:'loaded' as const,answers}))
      .catch((error: unknown) => {
        if (temporarilyUnavailable(error)) return {kind:'unavailable' as const,error};
        throw error;
      }),
    user.has('admissions.documents.manage') ? hasSyntheticDocuments(token, school.id, record.id).catch(() => false) : false,
  ]).catch(onAdmissionError);
  if (!workflow) return <AdmissionCaseFrame returnToCases={returnToCases}>
    <p className="eyebrow">Admissions</p>
    <h1>Admission case</h1>
    <section className="panel" aria-labelledby="case-pipeline-unavailable">
      <h2 id="case-pipeline-unavailable">Could not verify this admission pipeline</h2>
      <p role="alert">No decision or enrollment actions are available until this case’s pipeline can be checked.</p>
      <a className="button secondary" href={historyUrl(after >= 0 ? after : undefined)}>Check this case’s pipeline again</a>
    </section>
  </AdmissionCaseFrame>;
  // Do not require the current revision on an older history page. When it
  // is present, the case and its atomically recorded stage must match.
  const historyUnavailable = historyPage === null;
  const events = historyPage ?? [];
  const newerHistory = events.some((event) => event.revision > record.revision);
  const conflictingStage = events.some((event) =>
    event.revision === record.revision && event.nextStage !== record.stageKey);
  // A valid full page may stop before the current revision. With no look-ahead
  // and a cursor before it, a terminal page must contain that atomically recorded event.
  const missingCurrentHistory = !historyUnavailable && events.length <= CASE_PAGE && after < record.revision &&
    !events.some((event) => event.revision === record.revision);
  const historyConflict = newerHistory || conflictingStage || missingCurrentHistory;
  // An unavailable receipt cannot be used as proof there is no enrollment.
  const enrolled = enrollmentRead?.kind === 'loaded' ? enrollmentRead.enrolled : null;
  // Unavailable answers must not interrupt a verified enrollment handoff
  // or the read-only retry when an authorized enrollment read is inconclusive.
  // Do not turn a missing or inaccessible enrollment into that recovery state.
  if (answersRead.kind === 'unavailable' && !enrolled && enrollmentRead?.kind !== 'unavailable') throw answersRead.error;
  const answers = answersRead.kind === 'loaded' ? answersRead.answers : null;
  const placementOrigin = {
    caseId:record.id, caseListAfter:returnCursor.success ? returnCursor.data : undefined,
    ...(after >= 0 ? {revisionAfter:after} : {}),
  };
  const placementSelection = !historyUnavailable && !historyConflict && enrolled && canOpenAcademicPlacement(school.permissions)
    ? await sealAdmissionPlacement(key(), token, school.id, enrolled.studentId, placementOrigin) : null;
  const placementLink = placementSelection ? academicPlacementPath(school.id, placementSelection) : null;
  const placementHistoryLink = !historyUnavailable && !historyConflict && enrolled && !placementLink &&
    canReadRecordedPlacementHistory(school.permissions)
    ? recordedPlacementHistoryPath(school.id,enrolled.studentId) + '?' + new URLSearchParams({
      admission:await sealAdmissionPlacementHistory(key(),token,school.id,enrolled.studentId,placementOrigin),
    }) : null;
  const invoiceReview = !historyUnavailable && !historyConflict && enrolled && canReviewAdmissionInvoices(school.permissions)
    ? admissionInvoiceReviewPath(school.id,record.id,await sealAdmissionInvoiceReview(key(),token,{
      school:school.id,caseReturn:{caseId:record.id,caseListAfter:returnCursor.success ? returnCursor.data : undefined,
        ...(after>=0 ? {revisionAfter:after}: {})},
      revision:record.revision,student:enrolled.studentId,enrolledAt:enrolled.enrolledAt,
    })) : null;
  const guardianHandoff=!historyUnavailable&&!historyConflict&&enrolled&&canUseAdmissionGuardianHandoff(school.permissions)
    ?admissionGuardianHandoffPath(school.id,record.id,await sealAdmissionGuardianHandoff(key(),token,{
      school:school.id,student:enrolled.studentId,caseRevision:record.revision,enrolledAt:enrolled.enrolledAt,
      source:{caseId:record.id,caseListAfter:returnCursor.success?returnCursor.data:undefined,...(after>=0?{revisionAfter:after}:{})},
    })):null;
  const certificateReview=!historyUnavailable&&!historyConflict&&record.outcome==='ADMITTED'&&enrolled&&canReviewAdmissionCertificates(school.permissions)
    ?admissionCertificateReviewPath(school.id,record.id,await sealAdmissionCertificateReview(key(),token,{
      school:school.id,student:enrolled.studentId,pipeline:record.pipelineId,source:placementOrigin,
      revision:record.revision,enrolledAt:enrolled.enrolledAt,
    })):null;
  const {stages, moveStatus, enrollmentStatus: verifiedEnrollmentStatus} = admissionNextSteps(record, workflow, user, enrolled !== null);
  const enrollmentStatus = enrollmentRead?.kind === 'unavailable' ? 'unavailable' : verifiedEnrollmentStatus;
  const labels = new Map(workflow.stages.map((stage) => [stage.key, stage.label]));
  const rows = events.slice(0, CASE_PAGE);
  const nextHistoryAfter = events.length > CASE_PAGE ? rows.at(-1)?.revision : undefined;
  // History is ascending and exclusive. The case revision is the latest
  // recorded stage; use it only to jump forward past the ordinary next page.
  const recentHistoryAfter = record.revision - CASE_PAGE;
  const workflowHref = url + '/pipelines/' + workflow.id +
    (returnCursor.success ? '?' + new URLSearchParams({caseListAfter: returnCursor.data}) : '') +
    (labels.has(record.stageKey) ? '#' + admissionStageAnchor(record.stageKey) : '');

  return <AdmissionCaseFrame returnToCases={returnToCases}>
      <p className="eyebrow">{historyUnavailable ? 'Admissions' : 'Case ' + record.reference}</p>
      <h1>{historyUnavailable ? 'Admission case' : record.applicantName}</h1>
      {historyUnavailable ? <section className="panel" aria-labelledby="case-history-unavailable">
        <h2 id="case-history-unavailable">History page temporarily unavailable</h2>
        <p role="alert">The selected page of stage history could not be checked. No changes were made.</p>
        <a className="button secondary" href={historyUrl(after >= 0 ? after : undefined)}>Retry this history page</a>
      </section> : historyConflict ? <section className="panel" aria-labelledby="case-changed">
        <h2 id="case-changed">Case status could not be verified</h2>
        {missingCurrentHistory && !newerHistory && !conflictingStage ? <>
          <p>Current case snapshot: <strong>{record.stageLabel}</strong> · {outcomeLabels[record.outcome]}</p>
          <p role="alert">The history page did not confirm this case’s recorded stage revision. Reload this case before continuing.</p>
        </> : <p role="alert">{newerHistory ? 'The case and its stage history were read at different revisions.'
          : 'The reported stage does not match the case history.'} Reload this case to see its current stage and available actions.</p>}
        <a className="button secondary" href={historyUrl(after >= 0 ? after : undefined)}>Reload this case</a>
      </section> : <>
      <div className="academic-layout">
        <section className="panel" aria-labelledby="case-stage">
          <h2 id="case-stage">Current stage</h2><p><strong>{record.stageLabel}</strong> · {outcomeLabels[record.outcome]}</p>
          <p>Pipeline: <Link href={workflowHref} prefetch={false}>{workflow.label}</Link></p>
          {documentRegister && <p><a className="text-link" href={documentRegister}>Open case document status</a></p>}
          {syntheticDocumentsEnabled && <p><Link href={href + '/test-documents' + (returnCursor.success ? '?' + new URLSearchParams({caseListAfter: returnCursor.data}) : '')} prefetch={false}>Synthetic document testing</Link></p>}
          {enrolled && <>
            <p>Enrolled as <Link prefetch={placementSelection ? false : undefined} href={'/workspace/' + school.id + '/students/' + enrolled.studentId +
              (placementSelection ? '?' + new URLSearchParams({placement:placementSelection}) : '')}>{enrolled.studentNumber}</Link>.</p>
            <p className="hint">Enrollment recorded at <time dateTime={enrolled.enrolledAt}>{date(enrolled.enrolledAt, 'medium')}</time>.</p>
          </>}
          {guardianHandoff&&<p><a className="button secondary" href={guardianHandoff}>Set up guardian access for this enrolled student</a></p>}
          {invoiceReview && <p><a className="button secondary" href={invoiceReview}>Review this student's issued invoices</a></p>}
          {certificateReview&&<p><a className="button secondary" href={certificateReview} referrerPolicy="no-referrer">Review Bonafide records for this enrolled student</a></p>}
          {placementLink && <p><Link className="button secondary" href={placementLink} prefetch={false}>Continue to class placement</Link></p>}
          {placementHistoryLink && <p><a className="button secondary" href={placementHistoryLink} referrerPolicy="no-referrer">Review recorded class placements</a></p>}
          {moveStatus === 'no-moves' && record.outcome === 'OPEN' && <p className="hint">No next stage is configured for this case.</p>}
          {moveStatus === 'read-only' && <p className="hint">You can review this case, but your role cannot move it to another stage.</p>}
          {moveStatus === 'decision-restricted' && <p className="hint">Only staff with decision permission can select a final outcome.</p>}
          {enrollmentStatus === 'unavailable' && <div>
            <p className="hint" role="status">Enrollment status could not be checked. Check again before making changes.</p>
            <a className="text-link" href={historyUrl(after >= 0 ? after : undefined)}>Check enrollment status</a>
          </div>}
          {enrollmentStatus === 'available' && <p className="hint">This case is approved. Enroll the applicant to create their student record.</p>}
          {enrollmentStatus === 'read-only' && <p className="hint">This case is approved and not yet enrolled. Your role cannot enroll the applicant.</p>}
          {enrollmentStatus === 'not-visible' && <p className="hint">Your role cannot view enrollment status for this approved case.</p>}
        </section>
        {stages.length > 0 &&
          <AdmissionUpdateForm key={'move-' + record.revision} school={school.id} caseId={record.id} revision={record.revision} operation="move" stages={stages} />}
        {enrollmentStatus === 'available' &&
          <AdmissionUpdateForm school={school.id} caseId={record.id} revision={record.revision} operation="enroll"
            returnContext={{...(returnCursor.success?{caseListAfter:returnCursor.data}:{}),...(after>=0?{revisionAfter:after}:{})}} />}
      </div>
      <section className="panel attendance-roster" aria-labelledby="case-answers">
        <h2 id="case-answers">Application form answers</h2>
        {answersRead.kind === 'unavailable' ? <>
          <p id="case-answers-unavailable" className="hint" role="status">Application form answers could not be checked.
            {enrolled && ' The recorded enrollment is verified.'}</p>
          {enrolled && <p><a className="text-link" href={historyUrl(after >= 0 ? after : undefined)} aria-describedby="case-answers-unavailable">Reload application form answers</a></p>}
        </> : answers === null ? <p className="hint">No public form submission is linked to this case.</p> :
          answers.length ? <dl className="academic-list">{answers.map((answer, index) => <div key={index} className="attendance-roster">
            <dt><strong>{answer.label}</strong></dt><dd>{answer.selected}</dd>
          </div>)}</dl> : <p className="hint">No multiple-choice answers were submitted.</p>}
      </section>
      <section className="panel attendance-roster" aria-labelledby="case-history">
        <h2 id="case-history">Stage history</h2>
        {rows.length ? <ol className="academic-list">{rows.map((event) => <li key={event.revision}>
          <div><strong>{event.previousStage ? (labels.get(event.previousStage) ?? event.previousStage) + ' → ' : 'Started at '}
            {labels.get(event.nextStage) ?? event.nextStage}</strong>
            <p className="hint"><time dateTime={event.occurredAt}>{date(event.occurredAt)}</time></p></div>
        </li>)}</ol> : <p>There are no events on this page.</p>}
        {(after >= 0 || events.length > CASE_PAGE) && <nav className="workspace-tools academic-pages" aria-label="History pages">
          {after >= 0 && <Link className="button secondary" href={historyUrl()}>First history page</Link>}
          {nextHistoryAfter !== undefined && <Link className="button secondary" href={historyUrl(nextHistoryAfter)}>Next history page</Link>}
          {nextHistoryAfter !== undefined && recentHistoryAfter > Math.max(after, nextHistoryAfter) &&
            <Link className="button secondary" href={historyUrl(recentHistoryAfter)} prefetch={false}>Jump to recent stage changes</Link>}
        </nav>}
      </section>
      </>}
  </AdmissionCaseFrame>;
}
