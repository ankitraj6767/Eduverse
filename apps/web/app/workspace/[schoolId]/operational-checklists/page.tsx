import type {Metadata} from 'next';
import {redirect} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getOperationalChecklistCapabilities} from '../../../../lib/operational-checklist-capability-api';
import {operationalChecklistGrants} from '../../../../lib/operational-checklist-capability-contracts';
import {getOperationalChecklistTemplates} from '../../../../lib/operational-checklist-day-api';
import {checklistDayPath,checklistKindLabels,checklistRoot,operationalChecklistDayChoice,operationalChecklistKind} from '../../../../lib/operational-checklist-day-contracts';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';
import styles from './checklist.module.css';

export const metadata:Metadata={title:'Daily operational checklists',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function OperationalChecklists({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {school,token}=await signedSchool((await params).schoolId);
  const capability=await academicView(getOperationalChecklistCapabilities(token,school.id));
  const caps={...operationalChecklistGrants(school.permissions,capability),schoolToday:capability.schoolToday};
  const root=checklistRoot(school.id);
  const raw=await searchParams;
  const query=operationalChecklistDayChoice.safeParse(raw);
  const invalid=!!Object.keys(raw).length&&(!query.success||query.data.day>caps.schoolToday);
  if(caps.canRead&&query.success&&!invalid)redirect(checklistDayPath(school.id,query.data.kind,query.data.day));
  const templates=caps.canRead?await academicView(getOperationalChecklistTemplates(token,school.id)):[];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school workspace" title="Daily operational checklists">
    <RevalidatePrivatePage/>
    <p>Use these checklists for routine work only. A completed checklist is not a safety certification.</p>
    {!caps.canRead ? <section className="panel">
      <h2>Checklist read access required</h2>
      <p>Viewing or reviewing a daily checklist requires checklist read access. Ask your school administrator if you need it.</p>
    </section> : <>
      <section className="panel" aria-labelledby="checklist-today">
        <h2 id="checklist-today">Open today’s routine</h2>
        <p>School today: <time dateTime={caps.schoolToday}>{caps.schoolToday}</time>.</p>
        {templates.length ? <ul className={styles.items} role="list">{templates.map(({kind,state,version})=>
          <li key={kind}><div><strong>{checklistKindLabels[kind]}</strong><p className="hint">Template version {version} · {state==='ACTIVE'?'Active':'Retired'}</p></div>
            <a className="button secondary" href={checklistDayPath(school.id,kind,caps.schoolToday)}>Open {checklistKindLabels[kind]} for today</a></li>)
        }</ul>:<p>No routine templates are configured for this school.</p>}
      </section>
      <section className="panel" aria-labelledby="choose-checklist">
        <h2 id="choose-checklist">Choose a specific school day</h2>
        <p>Choose the routine and date to view. Previous days are read-only.</p>
        <form action={root} method="get" className={styles.picker} aria-label="Choose a dated checklist">
          <label>Routine<select name="kind" defaultValue="" required>
            <option disabled value="">Select routine</option>
            {operationalChecklistKind.options.map((kind)=><option key={kind} value={kind}>{checklistKindLabels[kind]}</option>)}
          </select></label>
          <label>School date<input type="date" name="day" max={caps.schoolToday} required/></label>
          <button className="button" type="submit">Open selected checklist</button>
        </form>
        {invalid&&<p className="alert" role="alert">Choose a valid current or previous school date and a listed routine.</p>}
      </section>
    </>}
  </HomeworkFrame>;
}
