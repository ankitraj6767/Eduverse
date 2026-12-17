import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import {key} from '../../../../../lib/auth';
import {classAgendaDay,classAgendaPath} from '../../../../../lib/class-agenda-contracts';
import {sealClassAgenda} from '../../../../../lib/class-agenda-ticket';
import {WEEKDAYS} from '../../../../../lib/curriculum-contracts';
import {getExactLessonPlan,getLessonPlanContext,UnverifiedDatedLessonRead} from '../../../../../lib/dated-lesson-plan-api';
import {canDiscoverLessonPlan,dateIsInLessonPeriod,lessonDateQuery,lessonPlanPath,type LessonPeriodChoice} from '../../../../../lib/dated-lesson-plan-contracts';
import {openLessonSelection,sealLessonSelection} from '../../../../../lib/dated-lesson-plan-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {DatedLessonEditor} from './editor';
import {LessonPlanText} from './text';
import styles from './lesson.module.css';

export const metadata:Metadata={title:'Dated private lesson plan',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function matchingDates({startsOn,endsOn,weekday}:LessonPeriodChoice){
  // These are civil dates, not instants in the teacher's local time zone.
  const dayMs=86_400_000;
  const start=new Date(startsOn+'T00:00:00Z'),end=new Date(endsOn+'T00:00:00Z');
  const target=weekday%7;
  const first=start.getTime()+((target-start.getUTCDay()+7)%7)*dayMs;
  const last=end.getTime()-((end.getUTCDay()-target+7)%7)*dayMs;
  return first<=last?{min:new Date(first).toISOString().slice(0,10),max:new Date(last).toISOString().slice(0,10)}:null;
}

export default async function PrivateLessonPlanPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const parsed=lessonDateQuery.safeParse(await searchParams);
  if(!parsed.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!canDiscoverLessonPlan(school.permissions))notFound();
  const {selection,date}=parsed.data;
  const proven=await openLessonSelection(key(),token,school.id,selection);
  if(proven?.kind!=='period')notFound();
  const period=proven.period;
  const availableDates=matchingDates(period);
  const weekday=WEEKDAYS[period.weekday-1];
  const {year,cls,term}=period;
  const eligible=!!date&&dateIsInLessonPeriod(date,period);
  const invalidDate=!!date&&!eligible;
  const scope=eligible&&date?{school:school.id,year,cls,term,period:period.period,lessonOn:date}:null;
  let contextUnverified=false;
  // The first check and the post-404 recheck must preserve the same exact
  // manual recovery without ever converting an authorization denial into one.
  const readContext=()=>scope?academicView(getLessonPlanContext(token,scope)).catch((error:unknown)=>{
    if(!(error instanceof UnverifiedDatedLessonRead||
      (error instanceof ApiError&&[429,502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError')))throw error;
    contextUnverified=true;
    return null;
  }):Promise.resolve(null);
  let context=await readContext();
  const savedRead=scope&&context?await academicView(getExactLessonPlan(token,scope))
    .then((saved)=>({kind:'loaded' as const,saved}))
    .catch((error:unknown)=>{
      if(error instanceof UnverifiedDatedLessonRead||(error instanceof ApiError&&[502,503,504].includes(error.status))||
        (error instanceof DOMException&&error.name==='TimeoutError'))return {kind:'unavailable' as const};
      throw error;
    }):null;
  // A missing draft and lost exact assignment both use 404. Recheck the
  // same native context before showing a first draft or using edit authority.
  if(scope&&context&&savedRead?.kind==='loaded'&&savedRead.saved===null){
    context=await readContext();
  }
  const saved=savedRead?.kind==='loaded'?savedRead.saved:null;
  const revision=saved?.revision??0;
  const reviewed=scope&&savedRead?.kind==='loaded'&&context?.canDraft&&!context.closed&&revision<Number.MAX_SAFE_INTEGER
    ? await sealLessonSelection(key(),token,{kind:'review',scope,clock:{
      expectedRevision:revision,expectedSchoolDay:context.schoolToday,expectedTimezone:context.timezone,
    }}) : null;
  const agendaDate=classAgendaDay.safeParse(date);
  // Keep the current planning editor in this tab. The agenda independently
  // verifies its class and each source before showing calendar or exam data.
  const agendaHref=scope&&context&&savedRead?.kind==='loaded'&&school.permissions.includes('academics.read')&&agendaDate.success
    ? classAgendaPath(school.id,await sealClassAgenda(key(),token,{school:school.id,year,cls}))
      +'&'+new URLSearchParams({view:'day',on:agendaDate.data})
    : null;
  const parent='/workspace/'+school.id+'/timetable?'+new URLSearchParams({year,class:cls,term});
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Exact private staff plan" title="Dated lesson plan">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={parent}>Back to selected timetable</a></p>
    <p>Private draft planning only. This does not record completed teaching, change attendance, or assign teacher cover.</p>
    <section className="panel" aria-labelledby="lesson-date">
      <h2 id="lesson-date">Choose an exact school date</h2>
      {availableDates?<><p id="lesson-date-window">Choose a {weekday} in this period’s term, {period.startsOn} through {period.endsOn}.</p>
        <form action={'/workspace/'+school.id+'/timetable/lesson-plan'} method="get" className={styles.picker}
          aria-label="Choose exact lesson date">
          <input name="selection" type="hidden" value={selection}/>
          <label>School date<input type="date" name="date" min={availableDates.min} max={availableDates.max} step={7}
            defaultValue={eligible?date:undefined} required aria-invalid={invalidDate||undefined}
            aria-describedby={invalidDate?'lesson-date-window lesson-date-error':'lesson-date-window'}/></label>
          <button className="button secondary" type="submit">Open dated plan</button>
        </form>
        {invalidDate&&<p id="lesson-date-error" role="alert" className="alert">This school date does not match the selected period. Choose another date in its term.</p>}
      </>:<p>No {weekday} occurs in this period’s term.</p>}
    </section>
    {date&&contextUnverified&&<section className="panel" aria-labelledby="lesson-context-unavailable">
      <h2 id="lesson-context-unavailable">Could not verify the selected dated period</h2>
      <p role="status">No plan is shown. Retry to check the selected date again.</p>
      <a className="button secondary" href={lessonPlanPath(school.id,selection,date)}>Retry this dated plan</a>
    </section>}
    {date&&savedRead?.kind==='unavailable'&&<section className="panel" aria-labelledby="lesson-plan-unavailable">
      <h2 id="lesson-plan-unavailable">Could not check the saved draft for this date</h2>
      <p role="status">No plan is shown. Retry to check the selected date again.</p>
      <a className="button secondary" href={lessonPlanPath(school.id,selection,date)}>Retry this dated plan</a>
    </section>}
    {context&&date&&savedRead?.kind==='loaded'&&<section className="panel" aria-labelledby="lesson-period">
      <h2 id="lesson-period">{context.classLabel} · {context.subjectLabel}</h2>
      <p><time dateTime={date}>{date}</time> · {context.startsAt}–{context.endsAt} ({context.timezone}).</p>
      {agendaHref&&<p><a className="text-link" href={agendaHref} target="_blank" rel="noopener noreferrer">
        View this class’s agenda for this date (opens in a new tab)
      </a></p>}
      {context.closed ? <p className="alert" role="status">The school calendar closes this period. The plan is read-only.</p>
        : !context.canDraft&&<p className="hint">This date, local time or your current authorization does not allow drafting.</p>}
      {saved?<>
        <h3>Latest saved draft · Revision {saved.revision}</h3>
        <p>Timezone recorded with this revision: {saved.plannedTimezone}.</p>
        <LessonPlanText text={{objective:saved.objective,activities:saved.activities,wrapUp:saved.wrapUp}}/>
      </>:<p>No saved draft is available for this exact dated period.</p>}
    </section>}
    {reviewed&&date&&context&&<DatedLessonEditor school={school.id} ticket={reviewed} date={date} schoolToday={context.schoolToday} timezone={context.timezone}
      revision={revision} initial={saved?{objective:saved.objective,activities:saved.activities,wrapUp:saved.wrapUp}:{objective:'',activities:[''],wrapUp:null}}
      reloadPath={lessonPlanPath(school.id,selection,date)}/>}
  </HomeworkFrame>;
}
