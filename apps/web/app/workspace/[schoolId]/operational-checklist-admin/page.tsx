import type {Metadata} from 'next';
import {academicView} from '../../../../lib/academic-view';
import {checklistAdminPath,checklistAdminKnownRevision} from '../../../../lib/operational-checklist-admin-contracts';
import {ChecklistTemplateListUnverified,getCompleteOperationalChecklistTemplates} from '../../../../lib/operational-checklist-day-api';
import {checklistKindLabels,checklistCodeLabels,operationalChecklistKind} from '../../../../lib/operational-checklist-day-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {checklistAdminAccess} from './access';
import {ChecklistRetireForm,ChecklistTemplateEditor} from './forms';

export const metadata:Metadata={title:'Operational checklist administration',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function OperationalChecklistAdmin({params}:{params:Promise<{schoolId:string}>}){
  const {school,token,caps,grants}=await checklistAdminAccess((await params).schoolId);
  const templates=grants.canRead?await academicView(getCompleteOperationalChecklistTemplates(token,school.id).catch(cause=>{
    if(cause instanceof ChecklistTemplateListUnverified)return null;
    throw cause;
  })):[];
  const missing=templates===null?[]:operationalChecklistKind.options.filter(kind=>!templates.some(row=>row.kind===kind));
  const base='/workspace/'+school.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School routine planning" title="Operational checklist administration">
    <p className="lead">Set reusable school routines from fixed item labels. Authorized staff may close a fully checked daily run after review.
      No personal notes or communications are collected. Routine completion is not safety certification.</p>
    <p>Today at this school: <time dateTime={caps.schoolToday}>{caps.schoolToday}</time>.</p>
    {grants.canRead&&<p><a href={base+'/operational-checklists'}>Daily operational checklists</a></p>}
    {grants.canClose&&!grants.canRead&&<p>Closing requires review of the exact dated checklist. This account cannot read its items, so closure is not offered here.</p>}
    {templates===null&&<section className="panel" aria-labelledby="routine-templates-unavailable">
      <h2 id="routine-templates-unavailable">Routine templates could not be verified</h2>
      <p>Template changes aren’t available until the complete list can be verified.</p>
      <p><a href={base+'/operational-checklist-admin'}>Retry checklist administration</a></p>
    </section>}
    {grants.canRead&&templates!==null&&<section className="panel" aria-labelledby="routine-templates">
      <h2 id="routine-templates">Saved routine templates</h2>
      {templates.length?<ul className={styles.items}>{templates.map(row=>{
        const editable=grants.canConfigure&&row.state==='ACTIVE'&&checklistAdminKnownRevision.safeParse(String(row.revision)).success;
        return <li className={styles.item} key={row.id}>
          <h3>{checklistKindLabels[row.kind]}</h3>
          <p>{row.state==='ACTIVE'?'Active':'Retired'} · Template version {row.version} · Revision {row.revision}</p>
          <ol>{row.itemCodes.map(code=><li key={code}>{checklistCodeLabels[code]}</li>)}</ol>
          {grants.canClose&&<p><a href={checklistAdminPath(school.id,{kind:row.kind,day:caps.schoolToday})}>Review today’s {checklistKindLabels[row.kind]} checklist</a></p>}
          {editable&&<>
            <details><summary>Edit this routine template</summary>
              <ChecklistTemplateEditor school={school.id} prior={row} allowedKinds={[row.kind]} canRead/>
            </details>
            <details><summary>Review permanent retirement</summary><ChecklistRetireForm school={school.id} prior={row}/></details>
          </>}
        </li>;
      })}</ul>:<p>No routine templates are configured.</p>}
    </section>}
    {grants.canConfigure&&missing.length>0&&<section className="panel" aria-labelledby="configure-routine">
      <h2 id="configure-routine">{grants.canRead?'Create a routine template':'Configure a known routine template'}</h2>
      <ChecklistTemplateEditor school={school.id} prior={null} allowedKinds={missing} canRead={grants.canRead}/>
    </section>}
  </HomeworkFrame>;
}
