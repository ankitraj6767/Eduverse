import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {assignedClasses} from '../../../../../lib/assigned-class-api';
import {activityAccessDenied,readActivityDay} from '../../../../../lib/class-activity-api';
import {ACTIVITY_READ,ACTIVITY_RECORD,activityCategory,activityDateInRange,activityLabels,activityPath,activityScope} from '../../../../../lib/class-activity-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {recordCategory} from './actions';

// Cross-origin referrers stay suppressed; native same-origin form POSTs retain their Origin.
export const metadata:Metadata={title:'Class activity log',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';

export default async function ClassActivityLog({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}) {
  const query=await searchParams;
  const scope=activityScope.safeParse({schoolId:(await params).schoolId,yearId:query.year,classId:query.class});
  if(!scope.success)notFound();
  const {school,token}=await signedSchool(scope.data.schoolId);
  if(!school.permissions.includes(ACTIVITY_READ))notFound();
  const row=(await academicView(assignedClasses(token,school.id,{requireCompleteResponse:true})))
    .find(({yearId,classId})=>yearId===scope.data.yearId&&classId===scope.data.classId);
  if(!row)notFound();
  const day=activityDateInRange(query.date,row.startsOn,row.endsOn);
  const read=await academicView(readActivityDay(token,scope.data,day??row.startsOn).catch((cause:unknown)=>{
    if(activityAccessDenied(cause))throw cause;
    return null;
  }));
  const result=day ? read : null;
  const candidate=activityCategory.safeParse(query.check);
  const review=activityCategory.safeParse(query.review);
  const canRecord=school.permissions.includes(ACTIVITY_RECORD);
  const base='/workspace/'+school.id+'/my-classes';
  const route=base+'/activity-log';
  // A client date is not authority for a future write. Spring uses its own
  // school-local clock; the UI uses the verified timezone only as a convenience.
  let today='';
  if(result)try {
    const parts=new Intl.DateTimeFormat('en',{timeZone:result.timezone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts();
    today=['year','month','day'].map(type=>parts.find(part=>part.type===type)?.value).join('-');
  }catch{/* Keep controls unavailable if the runtime cannot use the school timezone. */}
  const eligible=day&&today&&day<=today&&canRecord;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff view" title="Class activity log" beforeMain={<RetainedReportGuard/>}>
    <p><a className="text-link" href={base+'?'+new URLSearchParams({year:row.yearId,class:row.classId})}>Back to this assigned class</a></p>
    <section className="panel" aria-labelledby="class-activity-day">
      <h2 id="class-activity-day">{row.label} · {row.section}</h2>
      <p>Group activity categories only. This log does not record individual children or attendance.</p>
      <form method="get" action={route} aria-label="Choose a school activity date">
        <input type="hidden" name="year" value={row.yearId}/><input type="hidden" name="class" value={row.classId}/>
        <label>School activity date<input type="date" name="date" min={row.startsOn} max={row.endsOn} defaultValue={day??''} required/></label>
        <button className="button secondary" type="submit">View activity log</button>
      </form>
      {query.date!==undefined&&!day&&<p role="alert">Choose a date within this academic year.</p>}
      {!read&&<p role="alert">The activity log could not be verified. No categories are shown or editable.</p>}
    </section>
    {result&&day&&<section className="panel" aria-labelledby="class-activity-recorded">
      <h2 id="class-activity-recorded">Group activities for <time dateTime={day}>{day}</time></h2>
      <p>School timezone: {result.timezone}</p>
      <p><a className="text-link" href={base+'/activity-history/'+row.yearId+'/'+row.classId}>View historical group activity log</a></p>
      {result.categories.length?<ul aria-label="Recorded group activities">
        {result.categories.map(category=><li key={category}>{activityLabels[category]}
          {day===today&&school.permissions.includes('students.read')&&school.permissions.includes('class_activity_participation.read')&&
            <> <a className="text-link" href={route+'/participation?'+new URLSearchParams({
              year:row.yearId,class:row.classId,date:day,category,
            })}>View exact {activityLabels[category]} participation</a></>}
        </li>)}
      </ul>:<p>No group activity categories are recorded for this date.</p>}
      {candidate.success&&<p role="status">{result.categories.includes(candidate.data)
        ?activityLabels[candidate.data]+' is recorded for this date.':'The category could not be confirmed. Review the current list before trying again.'}</p>}
      {query.notice==='invalid-date'&&<p role="alert">The school rejected this date for recording.</p>}
      {query.notice==='unavailable'&&<p role="alert">The category could not be recorded because access could not be verified.</p>}
      {eligible&&review.success&&!result.categories.includes(review.data)?<form action={recordCategory.bind(null,scope.data,day,review.data)}>
        <p>Record {activityLabels[review.data]} for {row.label} · {row.section} on <time dateTime={day}>{day}</time>?</p>
        <button className="button" name="confirm" value="record" type="submit">Confirm group activity</button>{' '}
        <a className="text-link" href={activityPath(scope.data,day)}>Cancel</a>
      </form>:eligible&&<ul aria-label="Categories available to record">
        {activityCategory.options.filter(category=>!result.categories.includes(category)).map(category=><li key={category}>
          <a className="text-link" href={activityPath(scope.data,day)+'&review='+category}>Review {activityLabels[category]}</a>
        </li>)}
      </ul>}
    </section>}
  </HomeworkFrame>;
}
