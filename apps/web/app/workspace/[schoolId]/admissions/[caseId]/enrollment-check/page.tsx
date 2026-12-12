import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {key} from '../../../../../../lib/auth';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {checkRecordedEnrollment,enrollmentCheckPath,enrollmentCheckQuery,openEnrollmentCheck}
  from '../../../../../../lib/admission-enrollment-check';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {onAdmissionError,schoolForAdmissions} from '../../access';

export const metadata:Metadata={title:'Check recorded enrollment',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ExactEnrollmentCheck({params,searchParams}:{
  params:Promise<{schoolId:string;caseId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const route=await params,id=schoolIdSchema.safeParse(route.caseId);
  const query=enrollmentCheckQuery.safeParse(await searchParams);
  if(!id.success||!query.success)notFound();
  const {school,token,url}=await schoolForAdmissions(route.schoolId);
  if(!school.permissions.includes('students.read'))notFound();
  const expected=await openEnrollmentCheck(key(),token,school.id,id.data,query.data.selection);
  if(!expected)notFound();
  const observed=await checkRecordedEnrollment(token,school.id,id.data,expected.numberDigest).catch(onAdmissionError);
  const backQuery=new URLSearchParams();
  const {caseListAfter,revisionAfter}=expected.returnContext??{};
  if(caseListAfter)backQuery.set('caseListAfter',caseListAfter);
  if(revisionAfter!==undefined)backQuery.set('revisionAfter',String(revisionAfter));
  const back=url+'/'+id.data+(backQuery.size?'?'+backQuery:'');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private admissions workspace" title="Check recorded enrollment">
    <RevalidatePrivatePage />
    <section className="panel" aria-labelledby="recorded-enrollment-status">
      <h2 id="recorded-enrollment-status">Exact enrollment status</h2>
      {observed==='recorded'?<p role="status">An enrollment is recorded for this case and the submitted student number.</p>
        :<><p role="alert">No matching enrollment could be verified. This does not mean the request failed.</p>
          <p><a className="button secondary" href={enrollmentCheckPath(school.id,id.data,query.data.selection)}>
            Check this same enrollment again</a></p></>}
      <p>This read-only check did not resend enrollment. It does not identify who enrolled the student or confirm document review or class placement.</p>
      <a className="text-link" href={back}>Back to this admission case</a>
    </section>
  </HomeworkFrame>;
}
