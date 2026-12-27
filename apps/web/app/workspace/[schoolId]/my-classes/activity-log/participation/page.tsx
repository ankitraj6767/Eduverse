import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {signedSchool} from '../../../../../../lib/academic-view';
import {cookies} from 'next/headers';
import {cookieName,key,sessionToken} from '../../../../../../lib/auth';
import {activityLabels,activityPath} from '../../../../../../lib/class-activity-contracts';
import {canReadParticipation,canRecordParticipation,participationPath,participationQuery,participationScope,rosterPageSize} from '../../../../../../lib/class-participation-contracts';
import {readParticipationPage} from '../../../../../../lib/class-participation-api';
import {openParticipationStudent,sealParticipationStudent,sealParticipationReview} from '../../../../../../lib/class-participation-ticket';
import {ReviewedParticipationRecord} from './record-controls';
import {HomeworkFrame} from '../../../homework/frame';
import {RetainedReportGuard} from '../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Exact activity participation',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function ExactActivityParticipation({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=participationQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const q=query.data;
  const scope=participationScope.safeParse({schoolId:(await params).schoolId,yearId:q.year,classId:q.class,day:q.date,category:q.category});
  if(!scope.success)notFound();
  const {school,token}=await signedSchool(scope.data.schoolId);
  if(!canReadParticipation(school.permissions))notFound();
  const after=q.after??'';
  const student=q.selection?await openParticipationStudent(key(),token,scope.data,after,q.selection):undefined;
  if(student===null)notFound();
  const view=await readParticipationPage(token,scope.data,after,student).catch(()=>null);
  if(!view)notFound();
  const back=activityPath({schoolId:scope.data.schoolId,yearId:scope.data.yearId,classId:scope.data.classId},scope.data.day),
    label=activityLabels[scope.data.category];
  const links=view.kind==='roster'?await Promise.all(view.rows.slice(0,rosterPageSize).map(async row=>({
    row,href:participationPath(scope.data,after,await sealParticipationStudent(key(),token,scope.data,after,row)),
  }))):[];
  let recordTicket:string|undefined;
  if(view.kind==='marker'&&!view.recorded&&canRecordParticipation(view.school.permissions)){
    const session=(await cookies()).get(cookieName('session'))?.value;
    if(session&&await sessionToken()===token)recordTicket=await sealParticipationReview(key(),token,session,{
      scope:scope.data,after,student:view.student.id,studentNumber:view.student.studentNumber,displayName:view.student.displayName,
      schoolName:view.school.displayName,groupLabel:view.group.label,section:view.group.section,timezone:view.timezone,
    }).catch(()=>undefined);
  }
  return <HomeworkFrame schoolId={view.school.id} schoolName={view.school.displayName} caption="Private assigned staff view"
    title="Exact activity participation" beforeMain={<RetainedReportGuard/>}>
    <p><a className="text-link" href={back}>Back to this group activity log</a></p>
    <section className="panel" aria-labelledby="participation-scope">
      <h2 id="participation-scope">{label} · {view.group.label} · {view.group.section}</h2>
      <p>School date: <time dateTime={scope.data.day}>{scope.data.day}</time> ({view.timezone}).</p>
      <p>This {recordTicket?'':'read-only '}marker is a positive observation only, not attendance, absence or an assessment. It does not establish enrollment or release anything to families.</p>
      {view.kind==='roster'?<>
        <h3>Select one learner from this assigned roster page</h3>
        {links.length?<ul aria-label="Assigned learner choices">{links.map(({row,href})=><li key={row.id}>
          <a className="text-link" href={href} referrerPolicy="no-referrer">Check participation for {row.displayName} ({row.studentNumber})</a>
        </li>)}</ul>:<p>No learners listed on this roster page.</p>}
        {after&&<p><a className="text-link" href={participationPath(scope.data)}>First roster page</a></p>}
        {view.rows.length>rosterPageSize&&<p><a className="text-link" href={participationPath(scope.data,view.rows[rosterPageSize-1].studentNumber)}>Next roster page</a></p>}
      </>:<>
        <h3>{view.student.displayName} ({view.student.studentNumber})</h3>
        {!recordTicket&&<p role="status">{view.recorded?'A positive participation marker is recorded.':'No participation marker is recorded. This does not mean the learner did not participate.'}</p>}
        {recordTicket&&<ReviewedParticipationRecord key={view.student.id+'/'+scope.data.yearId+'/'+scope.data.classId+'/'+scope.data.day+'/'+scope.data.category} ticket={recordTicket} />}
        <p><a className="text-link" href={participationPath(scope.data,after)}>Back to this roster page</a></p>
      </>}
    </section>
  </HomeworkFrame>;
}
