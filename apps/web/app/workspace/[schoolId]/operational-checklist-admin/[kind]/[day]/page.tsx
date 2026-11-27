import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {checklistAdminDayScope,checklistAdminPath,checklistDailyPath,isClosableChecklistDay} from '../../../../../../lib/operational-checklist-admin-contracts';
import {getOperationalChecklistDay} from '../../../../../../lib/operational-checklist-day-api';
import {checklistCodeLabels,checklistKindLabels} from '../../../../../../lib/operational-checklist-day-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {checklistAdminAccess} from '../../access';
import {ChecklistCloseForm} from '../../forms';

export const metadata:Metadata={title:'Exact operational checklist closure',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactChecklistClosure({params}:{params:Promise<{schoolId:string;kind:string;day:string}>}){
  const raw=await params,scoped=checklistAdminDayScope.safeParse({school:raw.schoolId,kind:raw.kind,day:raw.day});
  if(!scoped.success)notFound();
  const scope=scoped.data;
  const {school,token,caps,grants}=await checklistAdminAccess(scope.school,'canClose');
  if(!grants.canRead||scope.day!==caps.schoolToday)notFound();
  const day=await academicView(getOperationalChecklistDay(token,scope.school,scope.kind,scope.day).catch(cause=>{
    if(cause instanceof ApiError&&cause.status===404)return null;
    throw cause;
  }));
  const closable=day&&isClosableChecklistDay(day,caps.schoolToday);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Exact school routine" title="Review daily checklist closure">
    <p><a href={checklistAdminPath(school.id)}>Back to checklist administration</a>
      {' · '}<a href={checklistDailyPath(school.id,scope)}>Open the daily checklist</a></p>
    <section className="panel" aria-labelledby="closure-run">
      <h2 id="closure-run">{checklistKindLabels[scope.kind]} · {scope.day}</h2>
      {!day?<p>No opened checklist is available for this school day.</p>:<>
        <p>{day.state==='CLOSED'?'Closed permanently':'Open'} · Frozen template version {day.templateVersion} · Revision {day.revision}</p>
        <ol>{day.items.map(item=><li key={item.code}>{checklistCodeLabels[item.code]} · <strong>{item.checked?'Checked':'Not checked'}</strong></li>)}</ol>
        <p>Routine completion is not safety certification.</p>
        {closable?<ChecklistCloseForm scope={scope} day={day}/>:
          day.state==='OPEN'&&<p>{day.items.some(item=>!item.checked)?'Every item must be checked before permanent closure.':'This exact daily checklist cannot be changed.'}</p>}
      </>}
    </section>
  </HomeworkFrame>;
}
