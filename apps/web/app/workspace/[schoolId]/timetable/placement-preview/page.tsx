import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {z} from 'zod';
import {key,sessionToken} from '../../../../../lib/auth';
import {placementPreviewId,loadPlacementPreviewCatalogue,sealPlacementPreview} from '../../../../../lib/manual-timetable-placement-preview';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {PlacementPreviewForm} from './form';
export const metadata:Metadata={title:'Check manual timetable placement',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
const query=z.strictObject({year:placementPreviewId,class:placementPreviewId,term:placementPreviewId});
export default async function PlacementPreviewPage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const school=placementPreviewId.safeParse((await params).schoolId),q=query.safeParse(await searchParams);
 if(!school.success||!q.success)notFound();const token=await sessionToken();if(!token)redirect('/workspace');
 const x={schoolId:school.data,yearId:q.data.year,classId:q.data.class,termId:q.data.term};
 const loaded=await loadPlacementPreviewCatalogue(token,x).catch(()=>null);
 if(!loaded||await sessionToken()!==token)notFound();
 const sealed=await sealPlacementPreview(key(),token,x,loaded.catalogue).catch(()=>null);
 if(!sealed||await sessionToken()!==token)notFound();
 const c=loaded.catalogue;
 return <HomeworkFrame schoolId={loaded.reader.id} schoolName={loaded.reader.displayName} caption="Private academic scheduling" title="Check manual timetable placement" beforeMain={<RetainedReportGuard/>}>
  <p><a href={'/workspace/'+school.data+'/timetable?'+new URLSearchParams(q.data)}>Back to this timetable</a></p>
  <p>{c.year.label} · {c.cls.label} · Section {c.cls.section} · {c.term.label} ({c.term.startsOn} to {c.term.endsOn})</p>
  <p>Check recorded recurring class, assigned teacher, room and retained cover clash rules for an explicit proposal. This observes recorded clashes only. It does not reserve a period, establish availability, authorize a write, or schedule anything.</p>
  {c.subjects.length?<PlacementPreviewForm key={sealed} scope={x} ticket={sealed} catalogue={c}/>:<p>No configured subjects are available for this exact year.</p>}
 </HomeworkFrame>;
}
