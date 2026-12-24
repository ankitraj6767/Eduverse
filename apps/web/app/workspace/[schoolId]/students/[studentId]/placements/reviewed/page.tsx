import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../../../../lib/auth';
import {currentPlacementStudent,reviewedPlacementScope,sealInitialPlacement} from '../../../../../../../lib/reviewed-manual-placement';
import {HomeworkFrame} from '../../../../homework/frame';
import {RetainedReportGuard} from '../../../../my-report-cards/print-controls';
import {ReviewedPlacementForm} from './form';
export const metadata:Metadata={title:'Review selected learner placement',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function ReviewedPlacementPage({params,searchParams}:{params:Promise<{schoolId:string;studentId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const x=reviewedPlacementScope.safeParse(await params);if(!x.success||Object.keys(await searchParams).length)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const first=await currentPlacementStudent(token,x.data).catch(()=>null);if(!first||await sessionToken()!==token)notFound();
 const initial=await sealInitialPlacement(key(),token,x.data,first.student).catch(()=>null);
 const current=await currentPlacementStudent(token,x.data,first.student).catch(()=>null);
 if(!initial||!current||await sessionToken()!==token)notFound();
 return <HomeworkFrame schoolId={current.school.id} schoolName={current.school.displayName} caption="Private student record" title="Review selected learner placement" beforeMain={<RetainedReportGuard/>}>
  <p><a href={'/workspace/'+current.school.id+'/students/'+current.student.id+'/placements'} referrerPolicy="no-referrer">Back to this student’s recorded placements</a></p>
  <section className="panel"><h2>Selected learner</h2><p>{current.student.displayName} · {current.student.studentNumber}</p>
   <p>Choose one academic year and class explicitly. Review only checks the existing record. It does not reserve a class, decide eligibility, enroll, promote, transfer or withdraw a learner.</p></section>
  <ReviewedPlacementForm scope={x.data} initial={initial}/>
 </HomeworkFrame>;
}
