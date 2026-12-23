import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../../../lib/auth';
import {currentTermCreationYear,reviewedTermScope,sealTermCreation} from '../../../../../../lib/reviewed-academic-term-creation';
import {HomeworkFrame} from '../../../homework/frame';
import {RetainedReportGuard} from '../../../my-report-cards/print-controls';
import {ReviewedTermForm} from './form';
export const metadata:Metadata={title:'Review new academic term',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedTermPage({params,searchParams}:{params:Promise<{schoolId:string;yearId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const x=reviewedTermScope.safeParse(await params);if(!x.success||Object.keys(await searchParams).length)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const observed=await currentTermCreationYear(token,x.data).catch(()=>null);
 if(!observed||await sessionToken()!==token)notFound();
 const initial=await sealTermCreation(key(),token,x.data,observed.year).catch(()=>null);
 const current=await currentTermCreationYear(token,x.data).catch(()=>null);
 if(!initial||!current||JSON.stringify(current.year)!==JSON.stringify(observed.year)||await sessionToken()!==token)notFound();
 return <HomeworkFrame schoolId={current.school.id} schoolName={current.school.displayName} caption="Private curriculum setup" title="Review new academic term" beforeMain={<RetainedReportGuard/>}>
  <p><a href={'/workspace/'+current.school.id+'/curriculum?'+new URLSearchParams({year:x.data.yearId})}>Back to selected year’s curriculum</a></p>
  <p>{current.year.label} · {current.year.startsOn} to {current.year.endsOn}</p>
  <p>Explicitly review one label and both inclusive dates within this selected year. Reviewing does not reserve a term, select an active term, assign learners, or change schedules or fees.</p>
  <ReviewedTermForm scope={x.data} initial={initial} year={current.year}/>
 </HomeworkFrame>;
}
