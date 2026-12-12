import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../../../../lib/academic-view';
import {key} from '../../../../../../../../../lib/auth';
import {reportCardScopeSchema} from '../../../../../../../../../lib/report-card-draft-contracts';
import {REPORT_CARD_PUBLISH,reportCardReviewUrl} from '../../../../../../../../../lib/report-card-review-contracts';
import {openReportReleaseCheck,readExactReportRelease,reportReleaseCheckPath,reportReleaseCheckQuery}
  from '../../../../../../../../../lib/report-card-release-check';
import {canReviewReleasedReportSources,releasedReportReviewPath} from '../../../../../../../../../lib/report-card-source-review-contracts';
import {sealReportSourceReview} from '../../../../../../../../../lib/report-card-source-review-ticket';
import {HomeworkFrame} from '../../../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Check exact report release',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ExactReportReleaseCheck({params,searchParams}:{
  params:Promise<{schoolId:string;yearId:string;termId:string;studentId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const scope=reportCardScopeSchema.safeParse(await params),query=reportReleaseCheckQuery.safeParse(await searchParams);
  if(!scope.success||!query.success)notFound();
  const {school,token}=await signedSchool(scope.data.schoolId);
  if(school.id!==scope.data.schoolId||!school.permissions.includes(REPORT_CARD_PUBLISH))notFound();
  const proof=await openReportReleaseCheck(key(),token,scope.data,query.data.selection);
  if(!proof)notFound();
  const observed=await academicView(readExactReportRelease(token,proof));
  // This check can identify the exact currently released version without
  // navigating via a possibly newer draft. The destination must reprove it.
  const sources=observed==='recorded'&&canReviewReleasedReportSources(school.permissions)
    ? await sealReportSourceReview(key(),token,{...proof.scope,version:proof.version})
      .then(selection=>releasedReportReviewPath(proof.scope,selection)).catch(()=>null)
    : null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Check exact report release">
    <RevalidatePrivatePage />
    <section className="panel" aria-label="Exact release readback">
      {observed==='recorded'?<p role="status">Reviewed report version {proof.version} is currently recorded as released.</p>:
        observed==='unavailable'?<p role="alert">The exact report release could not be checked right now.</p>:
          <p role="alert">The current review does not confirm this exact release.</p>}
      <p>This read did not resend the change, identify who released the report, or verify delivery to a student or guardian.</p>
      <nav className="workspace-tools" aria-label="Release check navigation">
        {observed!=='recorded'&&<a className="button secondary" href={reportReleaseCheckPath(scope.data,query.data.selection)}>Check this exact release again</a>}
        {sources&&<a className="button secondary" href={sources} referrerPolicy="no-referrer">Review sources for released version {proof.version}</a>}
        <a className="text-link" href={reportCardReviewUrl(scope.data)}>Back to exact report review</a>
      </nav>
    </section>
  </HomeworkFrame>;
}
