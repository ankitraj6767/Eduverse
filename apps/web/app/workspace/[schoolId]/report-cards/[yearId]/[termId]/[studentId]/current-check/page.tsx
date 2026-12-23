import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../../../lib/api';
import {sessionToken} from '../../../../../../../../lib/auth';
import {currentReportScope,currentReportDraftSchool,observeCurrentReportDraft,type CurrentReportObservation} from '../../../../../../../../lib/current-report-draft-check';
import {reportCardDraftUrl} from '../../../../../../../../lib/report-card-draft-contracts';
import {HomeworkFrame} from '../../../../../homework/frame';
import {RetainedReportGuard} from '../../../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Check current private report draft',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function CurrentPrivateReportCheck({params,searchParams}:{
 params:Promise<{schoolId:string;yearId:string;termId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
 const x=currentReportScope.safeParse(await params);if(!x.success||Object.keys(await searchParams).length)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 let observed:CurrentReportObservation={kind:'unavailable'};
 try{observed=(await observeCurrentReportDraft(token,x.data)).observed;}
 catch(error){if(error instanceof ApiError&&error.status===401)redirect('/workspace');
  if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
 }
 const school=await currentReportDraftSchool(token,x.data).catch(()=>null);
 if(!school||await sessionToken()!==token)notFound();
 const back=reportCardDraftUrl(x.data),check=back+'/current-check';
 return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school reporting" title="Check current private report draft" beforeMain={<RetainedReportGuard/>}>
  <section className="panel" aria-label="Current private draft observation">
   {observed.kind==='recorded'?<p role="status">Private draft version {observed.version} was recorded as current at the exact authorized check.</p>:
    observed.kind==='absent'?<p role="status">No report card was recorded in this exact currently authorized school, term and learner scope at the check.</p>:
     <p role="status">The exact current private draft could not be verified. This does not mean no report card exists.</p>}
   <p>This read-only observation does not establish who saved a version, whether anything was approved or released, or eligibility to create a draft. No report details are shown and nothing was changed.</p>
   <p><a href={check}>Check current private draft again</a></p>
   <p><a href={back}>Back to private draft composer</a></p>
  </section>
 </HomeworkFrame>;
}
