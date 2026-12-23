import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {key,sessionToken} from '../../../../../lib/auth';
import {dateIsInLessonPeriod} from '../../../../../lib/dated-lesson-plan-contracts';
import {openOriginalLesson,originalLessonQuery,originalLessonPath,sealOriginalLesson} from '../../../../../lib/original-lesson-ticket';
import {currentOriginalLessonAuthority,getOriginalContext,getOriginalDraft} from '../../../../../lib/original-lesson-api';
import {HomeworkFrame} from '../../homework/frame';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
import {DatedLessonEditor} from '../../timetable/lesson-plan/editor';
import {LessonPlanText} from '../../timetable/lesson-plan/text';
import {saveOriginalReviewedLesson} from './actions';
export const metadata:Metadata={title:'Original assigned dated lesson plan',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function OriginalLessonPage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const {schoolId}=await params,query=originalLessonQuery.safeParse(await searchParams);if(!query.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const entry=await openOriginalLesson(key(),token,schoolId,query.data.selection);if(entry?.kind!=='period')notFound();
 const {period}=entry,{date,selection}=query.data,auth=()=>currentOriginalLessonAuthority(token,period);
 let authority=await auth().catch(()=>null);
 if(!authority||await sessionToken()!==token||period.startsOn<authority.assignment.startsOn||period.endsOn>authority.assignment.endsOn)notFound();
 const back='/workspace/'+schoolId+'/my-regular-timetable?'+new URLSearchParams({year:period.year,class:period.cls,term:period.term});
 let loaded:null|{context:Awaited<ReturnType<typeof getOriginalContext>>;saved:Awaited<ReturnType<typeof getOriginalDraft>>;ticket:string|null}=null,failed=false;
 if(date&&dateIsInLessonPeriod(date,period)){
  const scope={school:period.school,year:period.year,cls:period.cls,term:period.term,period:period.period,lessonOn:date};
  try{
   const before=await getOriginalContext(token,scope),saved=await getOriginalDraft(token,scope),context=await getOriginalContext(token,scope),fresh=await auth();
   if(!fresh||await sessionToken()!==token)notFound();
   if(fresh.assignment.startsOn!==authority.assignment.startsOn||fresh.assignment.endsOn!==authority.assignment.endsOn||JSON.stringify(before)!==JSON.stringify(context))failed=true;
   else {
    authority=fresh;
    const revision=saved?.revision??0;
    const ticket=context.canDraft&&!context.closed&&revision<Number.MAX_SAFE_INTEGER
      ?await sealOriginalLesson(key(),token,{kind:'review',scope,clock:{expectedRevision:revision,expectedSchoolDay:context.schoolToday,expectedTimezone:context.timezone},prior:saved?.snapshotId??null}):null;
    if(await sessionToken()!==token)notFound();
    loaded={context,saved,ticket};
   }
  }catch(error){
   if(error instanceof ApiError&&error.status===401)redirect('/workspace');
   if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
   failed=true;
  }
  const checked=await auth().catch(()=>null);
  if(!checked||await sessionToken()!==token)notFound();
  if(checked.assignment.startsOn!==authority.assignment.startsOn||checked.assignment.endsOn!==authority.assignment.endsOn){loaded=null;failed=true;}
  authority=checked;
 }
 const path=originalLessonPath(schoolId,selection);
 return <HomeworkFrame schoolId={schoolId} schoolName={authority.school.displayName} caption="Original assigned private plan" title="My original assigned lesson plan" beforeMain={<RetainedReportGuard/>}>
 <p><a className="text-link" href={back}>Back to my regular periods</a></p>
 <p>This view uses only your original assigned-teacher authority, not broader academic grants or substitute coverage. Planning does not establish lesson delivery or attendance.</p>
 <form method="get" action={path.split('?')[0]} aria-label="Choose original assigned lesson date">
 <input type="hidden" name="selection" value={selection}/>
 <label>School date <input type="date" name="date" min={period.startsOn} max={period.endsOn} defaultValue={date} required/></label>
 <button type="submit" className="button secondary">Open dated plan</button>
 </form>
 {date&&!dateIsInLessonPeriod(date,period)&&<p role="alert">Choose a school date matching this recorded period's weekday and term.</p>}
 {failed&&<p role="status">The exact original assignment and plan could not be verified. No draft is shown.</p>}
 {loaded&&date&&<section className="panel" aria-labelledby="original-lesson"><h2 id="original-lesson">{loaded.context.classLabel} · {loaded.context.subjectLabel}</h2>
 <p><time dateTime={date}>{date}</time> · {loaded.context.startsAt}–{loaded.context.endsAt} ({loaded.context.timezone})</p>
 {loaded.saved?<><h3>Latest saved draft · Revision {loaded.saved.revision}</h3><LessonPlanText text={loaded.saved}/></>:<p>No saved draft was returned for this exact original period.</p>}
 {!loaded.ticket&&<p>This exact original occurrence is not currently editable.</p>}</section>}
 {loaded?.ticket&&date&&<DatedLessonEditor key={loaded.ticket} school={schoolId} ticket={loaded.ticket} date={date}
 schoolToday={loaded.context.schoolToday} timezone={loaded.context.timezone} revision={loaded.saved?.revision??0}
 initial={loaded.saved?{objective:loaded.saved.objective,activities:loaded.saved.activities,wrapUp:loaded.saved.wrapUp}:{objective:'',activities:[''],wrapUp:null}}
 reloadPath={originalLessonPath(schoolId,selection,date)} saveAction={saveOriginalReviewedLesson}/>}
 </HomeworkFrame>;
}
