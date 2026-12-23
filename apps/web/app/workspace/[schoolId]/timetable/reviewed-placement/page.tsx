import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {z} from 'zod';
import {key,sessionToken} from '../../../../../lib/auth';
import {placementPreviewId,loadPlacementPreviewCatalogue} from '../../../../../lib/manual-timetable-placement-preview';
import {sealInitialSchedule} from '../../../../../lib/reviewed-manual-schedule';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {ReviewedScheduleForm} from './form';
export const metadata:Metadata={title:'Review manual timetable scheduling',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
const query=z.strictObject({year:placementPreviewId,class:placementPreviewId,term:placementPreviewId});
export default async function ReviewedSchedulePage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const school=placementPreviewId.safeParse((await params).schoolId),q=query.safeParse(await searchParams);
 if(!school.success||!q.success)notFound();const token=await sessionToken();if(!token)redirect('/workspace');
 const x={schoolId:school.data,yearId:q.data.year,classId:q.data.class,termId:q.data.term};
 const loaded=await loadPlacementPreviewCatalogue(token,x).catch(()=>null);
 if(!loaded||await sessionToken()!==token)notFound();
 const sealed=await sealInitialSchedule(key(),token,x,loaded.catalogue).catch(()=>null);
 if(!sealed||await sessionToken()!==token)notFound();
 const c=loaded.catalogue;
 return <HomeworkFrame schoolId={loaded.reader.id} schoolName={loaded.reader.displayName} caption="Private academic scheduling" title="Review manual timetable scheduling" beforeMain={<RetainedReportGuard/>}>
  <p><a href={'/workspace/'+school.data+'/timetable?'+new URLSearchParams(q.data)}>Back to this timetable</a></p>
  <p>{c.year.label} · {c.cls.label} · Section {c.cls.section} · {c.term.label} ({c.term.startsOn} to {c.term.endsOn})</p>
  <p>Review one exact recurring school-local period before separately confirming a schedule request. This reviewed route does not assign a teacher. A review neither reserves a period nor guarantees availability.</p>
  {c.subjects.length?<ReviewedScheduleForm key={sealed} scope={x} ticket={sealed} catalogue={c}/>:<p>No configured subjects are available for this exact year.</p>}
 </HomeworkFrame>;
}
