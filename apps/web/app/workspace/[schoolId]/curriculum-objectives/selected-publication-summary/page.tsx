import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {z} from 'zod';
import {ApiError} from '../../../../../lib/api';
import {key,sessionToken} from '../../../../../lib/auth';
import {selectedPublicationId,selectedPublicationPagePath,loadPublicationSummaryCatalogue,sealPublicationSummaryCatalogue} from '../../../../../lib/selected-curriculum-publication-summary';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {SelectedPublicationForm} from './form';
export const metadata:Metadata={title:'Selected curriculum publication counts',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
const query=z.strictObject({yearId:selectedPublicationId.optional()});
export default async function SelectedPublicationSummaryPage({params,searchParams}:{
 params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
 const school=selectedPublicationId.safeParse((await params).schoolId),selected=query.safeParse(await searchParams);
 if(!school.success||!selected.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const loaded=await loadPublicationSummaryCatalogue(token,school.data,selected.data.yearId).catch(error=>{
  if(error instanceof ApiError&&error.status===401)redirect('/workspace');
  return null;
 });
 if(!loaded||await sessionToken()!==token)notFound();
 const catalogue=loaded.data;
 const sealed=catalogue?await sealPublicationSummaryCatalogue(key(),token,school.data,catalogue).catch(()=>null):null;
 if(await sessionToken()!==token)notFound();
 const path=selectedPublicationPagePath(school.data);
 return <HomeworkFrame schoolId={loaded.reader.id} schoolName={loaded.reader.displayName} title="Selected curriculum publication counts"
 caption="Private academic planning" beforeMain={<RetainedReportGuard/>}>
 <p><a href={'/workspace/'+school.data+'/curriculum-objectives'}>Back to curriculum objectives</a></p>
 <p>Read current published objectives for one exact configured school, academic year, term, class and explicit catalogue subjects. This does not read drafts or measure curriculum completion, teaching, delivery or learner progress.</p>
 <form id="selected-publication-year-picker" action={path} method="get" aria-label="Choose configured year">
  <label>Academic year<select name="yearId" required defaultValue={selected.data.yearId??''}>
   <option value="">Choose an academic year</option>
   {loaded.years.map(v=><option key={v.id} value={v.id}>{v.label} · {v.startsOn} to {v.endsOn}</option>)}
  </select></label>
  <button className="button secondary" type="submit">Load configured choices</button>
 </form>
 {catalogue&&<p><strong>Loaded academic year:</strong> {catalogue.year.label} · {catalogue.year.startsOn} to {catalogue.year.endsOn}. Changing the picker does not load another year; choose Load configured choices before checking again.</p>}
 {catalogue&&sealed&&catalogue.terms.length>0&&catalogue.classes.length>0&&catalogue.subjects.length>0?
  <SelectedPublicationForm key={sealed} school={school.data} ticket={sealed} catalogue={catalogue}/>:
  catalogue?<p role="status">This exact configured year does not currently have verifiable choices for an explicit check.</p>:null}
 </HomeworkFrame>;
}
