import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../../../lib/auth';
import {currentSubjectCreationYear,reviewedSubjectScope,sealSubjectCreation} from '../../../../../../lib/reviewed-academic-subject-creation';
import {HomeworkFrame} from '../../../homework/frame';
import {RetainedReportGuard} from '../../../my-report-cards/print-controls';
import {ReviewedSubjectForm} from './form';
export const metadata:Metadata={title:'Review new academic subject',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedSubjectPage({params,searchParams}:{params:Promise<{schoolId:string;yearId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const x=reviewedSubjectScope.safeParse(await params);if(!x.success||Object.keys(await searchParams).length)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const observed=await currentSubjectCreationYear(token,x.data).catch(()=>null);
 if(!observed||await sessionToken()!==token)notFound();
 const initial=await sealSubjectCreation(key(),token,x.data,observed.year).catch(()=>null);
 const current=await currentSubjectCreationYear(token,x.data).catch(()=>null);
 if(!initial||!current||JSON.stringify(current.year)!==JSON.stringify(observed.year)||await sessionToken()!==token)notFound();
 return <HomeworkFrame schoolId={current.school.id} schoolName={current.school.displayName} caption="Private curriculum setup" title="Review new academic subject" beforeMain={<RetainedReportGuard/>}>
  <p><a href={'/workspace/'+current.school.id+'/curriculum?'+new URLSearchParams({year:x.data.yearId})}>Back to selected year’s curriculum</a></p>
  <p>{current.year.label} · {current.year.startsOn} to {current.year.endsOn}</p>
  <p>Explicitly review one subject code and label in this selected year. Codes are stored uppercase; distinct codes may share a label. Reviewing does not reserve a code, assign learners, or change schedules or fees.</p>
  <ReviewedSubjectForm scope={x.data} initial={initial}/>
 </HomeworkFrame>;
}
