import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {key} from '../../../../../../lib/auth';
import {getOperationalChecklistCapabilities} from '../../../../../../lib/operational-checklist-capability-api';
import {operationalChecklistGrants} from '../../../../../../lib/operational-checklist-capability-contracts';
import {getOperationalChecklistTemplates,readChecklistDayIfOpened} from '../../../../../../lib/operational-checklist-day-api';
import {checklistCodeLabels,checklistDayPath,checklistKindLabels,checklistRoot,operationalChecklistDayChoice} from '../../../../../../lib/operational-checklist-day-contracts';
import {sealOperationalChecklistDay} from '../../../../../../lib/operational-checklist-day-ticket';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import styles from '../../checklist.module.css';
import {ChecklistReview,type ChecklistReviewOption} from './review';

export const metadata:Metadata={title:'Dated operational checklist',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function OperationalChecklistDayPage({params}:{
  params:Promise<{schoolId:string;kind:string;day:string}>;
}){
  const raw=await params;
  const parsed=operationalChecklistDayChoice.safeParse({kind:raw.kind,day:raw.day});
  if(!parsed.success)notFound();
  const {kind,day}=parsed.data;
  const {school,token}=await signedSchool(raw.schoolId);
  const capability=await academicView(getOperationalChecklistCapabilities(token,school.id));
  const caps={...operationalChecklistGrants(school.permissions,capability),schoolToday:capability.schoolToday};
  if(!caps.canRead||day>caps.schoolToday)notFound();
  const scope={school:school.id,kind,day};
  const current=day===caps.schoolToday;
  const root=checklistRoot(school.id);
  const daily=await academicView(readChecklistDayIfOpened(token,scope).catch((error:unknown)=>{
    if(!current&&((error instanceof ApiError&&[502,503,504].includes(error.status))||
        (error instanceof DOMException&&error.name==='TimeoutError')))return 'unavailable' as const;
    throw error;
  }));
  if(daily==='unavailable')return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private school workspace" title="Historical checklist unavailable">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={root}>Daily operational checklists</a></p>
    <section className="panel" aria-labelledby="historical-checklist-retry">
      <h2 id="historical-checklist-retry">Could not verify this historical checklist</h2>
      <p role="status">No routine items are shown until this school day can be checked.</p>
      <p><a className="button secondary" href={checklistDayPath(school.id,kind,day)}>Retry this checklist</a></p>
    </section>
  </HomeworkFrame>;
  const template=!daily&&current&&caps.canComplete
    ? (await academicView(getOperationalChecklistTemplates(token,school.id))).find((item)=>item.kind===kind&&item.state==='ACTIVE')
    : undefined;
  const name=checklistKindLabels[kind];
  const options:ChecklistReviewOption[]=[];
  if(template){
    options.push({key:'start',label:'Review start of '+name,
      description:'Open '+name+' for '+day+' with template version '+template.version+'. This freezes the listed routine items for this day.',
      ticket:await sealOperationalChecklistDay(key(),token,scope,{operation:'start',revision:template.revision})});
  }
  if(daily?.state==='OPEN'&&current&&caps.canComplete){
    options.push(...await Promise.all(daily.items.map(async({code,checked})=>{
      const label=checklistCodeLabels[code];
      const verb=checked?'Undo check for':'Check';
      return {key:code,label:'Review: '+verb+' '+label,
        description:verb+' “'+label+'” for '+name+' on '+day+'. This changes only that item.',
        ticket:await sealOperationalChecklistDay(key(),token,scope,{
          operation:'item',id:daily.id,code,state:checked?'UNCHECKED':'CHECKED',revision:daily.revision,
        })};
    })));
  }
  const canClose=!!daily&&daily.state==='OPEN'&&current&&caps.canClose&&daily.items.every(({checked})=>checked);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school workspace" title={name+' checklist'}>
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={root}>Daily operational checklists</a></p>
    <p>School date: <time dateTime={day}>{day}</time>. Routine records are not safety certification.</p>
    <section className="panel" aria-labelledby="checklist-day">
      <h2 id="checklist-day">Routine status</h2>
      {daily ? <>
        <p><strong>{daily.state==='OPEN'?'Open':'Closed'}</strong> · Frozen template version {daily.templateVersion} · Revision {daily.revision}.</p>
        <p><a className="text-link" href={checklistDayPath(school.id,kind,day)+'/history'}>View recorded item changes</a></p>
        {!current&&<p className="hint">This school day is in the past. Its checklist is read-only.</p>}
        {current&&daily.state==='CLOSED'&&<p className="hint">Closed routines cannot be reopened or changed.</p>}
        {current&&daily.state==='OPEN'&&!caps.canComplete&&<p className="hint">You can view this checklist but do not have permission to check or undo items.</p>}
        <ul className={styles.items} aria-label="Frozen routine items">{daily.items.map(({code,checked})=>
          <li key={code}><strong>{checklistCodeLabels[code]}</strong><span>{checked?'Checked':'Not checked'}</span></li>)}</ul>
      </>:<>
        <p>No routine was opened for this exact school date.</p>
        {template&&<>
          <p>Starting now will freeze template version {template.version} for this school day.</p>
          <ul className={styles.items} aria-label="Items to freeze">{template.itemCodes.map((code)=><li key={code}>{checklistCodeLabels[code]}</li>)}</ul>
        </>}
        {!template&&current&&<p className="hint">No start action is available with the current template and permissions.</p>}
      </>}
      {canClose&&<a className="button secondary" href={'/workspace/'+school.id+'/operational-checklist-admin/'+kind+'/'+day}>Review closing this routine</a>}
    </section>
    {options.length>0&&<ChecklistReview options={options}/>}
  </HomeworkFrame>;
}
