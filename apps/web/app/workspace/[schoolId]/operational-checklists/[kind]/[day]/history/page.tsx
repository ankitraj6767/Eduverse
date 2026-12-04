import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {z} from 'zod';
import {academicView,signedSchool} from '../../../../../../../lib/academic-view';
import {ApiError,response} from '../../../../../../../lib/api';
import {operationalChecklistApiBase} from '../../../../../../../lib/operational-checklist-capability-api';
import {operationalChecklistCapabilities,operationalChecklistGrants} from '../../../../../../../lib/operational-checklist-capability-contracts';
import {checklistCodeLabels,checklistDayPath,checklistKindLabels,operationalChecklistDay,operationalChecklistDayChoice,type OperationalChecklistCode} from '../../../../../../../lib/operational-checklist-day-contracts';
import {parseChecklistHistory,readWholeChecklistJson,UnverifiedChecklistHistory} from '../../../../../../../lib/operational-checklist-history';
import {HomeworkFrame} from '../../../../homework/frame';
import {RevalidatePrivatePage} from '../../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Recorded checklist item changes',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const cursor=z.string().regex(/^[1-9][0-9]{0,15}$/).transform(Number).refine(n=>Number.isSafeInteger(n)&&n>=2&&n<Number.MAX_SAFE_INTEGER);
const privateCapability=operationalChecklistCapabilities.strict();
const pageChoice=z.strictObject({after:cursor.optional(),revision:cursor.optional()})
  .refine(q=>(q.after===undefined)===(q.revision===undefined));

export default async function ChecklistItemHistoryPage({params,searchParams}:{
  params:Promise<{schoolId:string;kind:string;day:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const selection=await params;
  const date=operationalChecklistDayChoice.safeParse({kind:selection.kind,day:selection.day});
  const page=pageChoice.safeParse(await searchParams);
  if(!date.success||!page.success)notFound();
  const {kind,day}=date.data;
  const position=page.data;
  const {school,token}=await signedSchool(selection.schoolId);
  const caps=await academicView(response(operationalChecklistApiBase(school.id)+'/capabilities',token)
    .then(readWholeChecklistJson).then((body:unknown)=>{
      const parsed=privateCapability.safeParse(body);
      if(!parsed.success)throw new UnverifiedChecklistHistory();
      return parsed.data;
    }).catch((error:unknown)=>{
      if(error instanceof UnverifiedChecklistHistory||
          (error instanceof ApiError&&[502,503,504].includes(error.status))||
          (error instanceof DOMException&&error.name==='TimeoutError'))return null;
      throw error;
    }));
  if(caps&&(!operationalChecklistGrants(school.permissions,caps).canRead||day>caps.schoolToday))notFound();
  const url=checklistDayPath(school.id,kind,day), historyUrl=url+'/history';
  const exact='/api/v1/schools/'+school.id+'/operational-checklists/templates/'+kind+'/days/'+day;
  async function load(){
    const snapshot=operationalChecklistDay.safeParse(await readWholeChecklistJson(await response(exact,token)));
    if(!snapshot.success||snapshot.data.kind!==kind||snapshot.data.day!==day)throw new UnverifiedChecklistHistory();
    const run=snapshot.data;
    if(position.revision!==undefined&&position.revision!==run.revision)throw new UnverifiedChecklistHistory();
    const query=new URLSearchParams({run:run.id,revision:String(run.revision)});
    if(position.after!==undefined)query.set('after',String(position.after));
    const history=parseChecklistHistory(await readWholeChecklistJson(await response(exact+'/history?'+query,token)),run,position.after);
    return {run,history};
  }
  const result=caps?await academicView(load().catch((error:unknown)=>{
    if(error instanceof UnverifiedChecklistHistory||
        (error instanceof ApiError&&[400,404,409,502,503,504].includes(error.status))||
        (error instanceof DOMException&&error.name==='TimeoutError'))return null;
    throw error;
  })):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school workspace" title="Recorded checklist item changes">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={url}>Back to this checklist</a></p>
    <p>{checklistKindLabels[kind]} · School date <time dateTime={day}>{day}</time></p>
    {result?<section className="panel" aria-label="Verified item changes">
      <p>Frozen template version {result.run.templateVersion} · Compared through routine revision {result.run.revision}.</p>
      <p>Only recorded check and undo steps are shown. Starting and closing are not item changes.</p>
      {result.history.changes.length>0?<ol>{result.history.changes.map(({revision,code,checked})=>
        <li key={revision}>Revision {revision} · {checklistCodeLabels[code as OperationalChecklistCode]}: {checked?'Checked':'Check undone'}</li>)}</ol>:
        <p>No item changes were recorded at this verified routine revision.</p>}
      {result.history.nextAfter!==null&&<p><a href={historyUrl+'?'+new URLSearchParams({after:String(result.history.nextAfter),revision:String(result.run.revision)})}>Next recorded changes</a></p>}
    </section>:<section className="panel" aria-label="Item history unavailable">
      <p role="alert">The item changes for this exact routine could not be verified. No history is shown.</p>
      <p><a href={historyUrl}>Check this routine’s current item history</a></p>
    </section>}
  </HomeworkFrame>;
}
