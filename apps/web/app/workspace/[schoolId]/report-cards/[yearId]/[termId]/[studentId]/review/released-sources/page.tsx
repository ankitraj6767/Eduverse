import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../../../../lib/api';
import {key} from '../../../../../../../../../lib/auth';
import {draftRosterSourceForTerm,withDraftRosterSource} from '../../../../../../../../../lib/report-card-discovery-contracts';
import {REPORT_CARD_DRAFT,reportCardDraftUrl} from '../../../../../../../../../lib/report-card-draft-contracts';
import {openReportReviewReturn,withReportReviewReturn} from '../../../../../../../../../lib/report-card-review-return-ticket';
import {getReleasedReportSources,IncompleteAttendanceComparison} from '../../../../../../../../../lib/report-card-source-review-api';
import {canCompareReleasedAttendance,canReviewReleasedReportSources,examSourceMessages,releasedAttendanceMessage,releasedReportReviewPath,releasedReportScope,reportSourceQuery}
  from '../../../../../../../../../lib/report-card-source-review-contracts';
import {openReportSourceReview} from '../../../../../../../../../lib/report-card-source-review-ticket';
import {HomeworkFrame} from '../../../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../../../my-report-cards/print-controls';
import {RestorePassiveReview} from './restore-passive-review';
import styles from './sources.module.css';

export const metadata:Metadata={title:'Released report source review',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ReleasedSourceReviewPage({params,searchParams}:{
  params:Promise<{schoolId:string;yearId:string;termId:string;studentId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {reviewRoster,roster,rosterAfter,rosterCohortAfter,...sourceQuery}=await searchParams;
  const scope=releasedReportScope.safeParse(await params), query=reportSourceQuery.safeParse(sourceQuery);
  if(!scope.success||!query.success)notFound();
  const {school,token}=await signedSchool(scope.data.schoolId);
  if(!canReviewReleasedReportSources(school.permissions))notFound();
  const selected=await openReportSourceReview(key(),token,scope.data,query.data.review);
  if(!selected)notFound();
  const compareAttendance=query.data.compareAttendance==='true';
  const canCompare=canCompareReleasedAttendance(school.permissions);
  if(compareAttendance&&!canCompare)notFound();
  const sources=await academicView(getReleasedReportSources(token,selected,compareAttendance)).catch((error:unknown)=>{
    if(error instanceof IncompleteAttendanceComparison)return null;
    if(!compareAttendance&&((error instanceof ApiError&&[502,503,504].includes(error.status))||
        (error instanceof DOMException&&error.name==='TimeoutError')))return null;
    throw error;
  });
  const canDraft=school.permissions.includes(REPORT_CARD_DRAFT);
  // This value is navigation only, separate from the exact source selector and comparison opt-in.
  const verifiedReturn=!canDraft && typeof reviewRoster==='string' && await openReportReviewReturn(key(),token,scope.data,reviewRoster)
    ? reviewRoster : undefined;
  // Drafters can return through exact review; the draft itself still checks the class.
  const draftReturn=canDraft&&!compareAttendance?draftRosterSourceForTerm({roster,rosterAfter,rosterCohortAfter},scope.data.termId):undefined;
  const back=withReportReviewReturn(withDraftRosterSource(releasedReportReviewPath(scope.data),draftReturn),verifiedReturn);
  const passivePath=withReportReviewReturn(releasedReportReviewPath(scope.data,query.data.review),verifiedReturn);
  if(!sources)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Released report source review">
    {compareAttendance?<RestorePassiveReview href={passivePath}/>:<RevalidatePrivatePage/>}
    <section className="panel" aria-labelledby="released-sources-unavailable">
      <h2 id="released-sources-unavailable">{compareAttendance?'Attendance comparison could not be verified':'Released report sources temporarily unavailable'}</h2>
      <p role="status">{compareAttendance?'No attendance match or difference was established. No release or delivery status was verified here.':
        'We couldn’t check this report’s source information. No release or delivery status was verified here.'}</p>
      <p><a className="button secondary" href={passivePath}>{compareAttendance?'Back to source review without comparing':'Retry this released source review'}</a></p>
      <p><a className="text-link" href={back}>Back to exact report review</a></p>
    </section>
  </HomeworkFrame>;
  const exams=examSourceMessages[sources.examSources],attendance=releasedAttendanceMessage(sources.attendanceSources,compareAttendance);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Released report source review">
    {compareAttendance?<RestorePassiveReview href={passivePath}/>:<RevalidatePrivatePage/>}
    <p><a className="text-link" href={back}>Back to exact report review</a></p>
    <h2>Released version {sources.version}</h2>
    {canDraft&&<p><a className="button secondary"
      href={reportCardDraftUrl(scope.data,{version:selected.version})+'&'+new URLSearchParams({fromReleasedSource:query.data.review})}>Open saved draft version {selected.version}</a></p>}
    <p>This read-only view covers only source information for this exact released version. It does not establish report or full-term currentness,
      change the report, or make a delivery decision.</p>
    <div className={styles.sources}>
      <section className="panel" aria-labelledby="released-exam-sources">
        <h2 id="released-exam-sources">Exam source references</h2>
        <p><strong>{exams.label}</strong></p><p>{exams.detail}</p>
      </section>
      <section className="panel" aria-labelledby="released-attendance-sources">
        <h2 id="released-attendance-sources">Attendance source review</h2>
        <p><strong>{attendance.label}</strong></p><p>{attendance.detail}</p>
        {compareAttendance?<p><a className="text-link" href={passivePath}>Back to source review without comparing</a></p>:
          canCompare&&sources.attendanceSources!=='NOT_INCLUDED'&&<form method="get">
            <input type="hidden" name="review" value={query.data.review}/>
            {verifiedReturn&&<input type="hidden" name="reviewRoster" value={verifiedReturn}/>}
            <button type="submit" className="button secondary" name="compareAttendance" value="true">Compare captured attendance</button>
          </form>}
      </section>
    </div>
  </HomeworkFrame>;
}
