import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {key,sessionToken} from '../../../../../lib/auth';
import {assignedReviewPreflightQuery,openAssignedReviewPreflight,observeAssignedReviewPreflight} from '../../../../../lib/assigned-report-review-preflight';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Check recorded report review intent',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function AssignedReportReviewPreflightPage({params,searchParams}:{
 params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
 const {schoolId}=await params,query=assignedReviewPreflightQuery.safeParse(await searchParams);if(!query.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const exact=await openAssignedReviewPreflight(key(),token,schoolId,query.data.selected);if(!exact)notFound();
 const checked=await observeAssignedReviewPreflight(token,exact).catch(error=>{
  if(error instanceof ApiError&&error.status===401)redirect('/workspace');
  return null;
 });
 if(!checked||await sessionToken()!==token)notFound();
 const kind=exact.intent==='APPROVE'?'approval':'release';
 return <HomeworkFrame schoolId={checked.school.id} schoolName={checked.school.displayName}
  title="Check recorded report review intent" caption="Assigned private report review" beforeMain={<RetainedReportGuard/>}>
  <p><a href={'/workspace/'+schoolId+'/assigned-report-drafts'}>Back to assigned report drafts</a></p>
  <section className="panel" aria-labelledby="recorded-review-intent">
   <h2 id="recorded-review-intent">Recorded {kind} intent for the selected saved draft</h2>
   <p>Saved draft version {exact.currentDraftVersion}, reviewed revision {exact.reviewRevision}.</p>
   {checked.observed===null?<p role="status">The exact recorded state could not be verified. Return to the saved draft and select it again before drawing a conclusion.</p>:
    checked.observed==='MATCHES_RECORDED_STATE'?<p role="status">The exact requested intent matches the recorded version state at this check.</p>:
      <p role="status">The exact requested intent does not match the recorded version state at this check.</p>}
   <p>This is only a point-in-time observation of stored versions. It is not a permission to act, a source-freshness or reviewer-separation check, an approved or released record, or proof of guardian access or delivery. No report was changed.</p>
  </section>
 </HomeworkFrame>;
}
