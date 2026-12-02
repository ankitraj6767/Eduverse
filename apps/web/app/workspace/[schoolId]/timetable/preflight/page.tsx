import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {ACADEMICS_MANAGE,ACADEMICS_READ} from '../../../../../lib/contracts';
import {termWeekdays} from '../../../../../lib/curriculum-contracts';
import {isPreflightUnavailable,observedClassConflicts,preflightClass,preflightTerms} from '../../../../../lib/timetable-preflight-api';
import {
  MAX_PREFLIGHT_TERMS,preflightQuery,schoolTimetablePath,timetableProposal,weekdayLabel,
} from '../../../../../lib/timetable-preflight-contracts';
import {HomeworkFrame} from '../../homework/frame';

export const metadata:Metadata={title:'Check timetable class conflicts',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function TimetablePreflight({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const decoded=preflightQuery.safeParse(await searchParams);
  if(!decoded.success)notFound();
  const {year,class:cls,term:termId,weekday,startsAt,endsAt}=decoded.data;
  const {school,token}=await signedSchool((await params).schoolId);
  if(![ACADEMICS_READ,ACADEMICS_MANAGE].every(grant=>school.permissions.includes(grant)))notFound();
  const scope={year,class:cls,term:termId};
  const back=schoolTimetablePath(school.id,scope);
  const verified=await academicView(Promise.all([
    preflightClass(token,school.id,scope),preflightTerms(token,school.id,scope),
  ])).catch((error:unknown)=>{
    if(isPreflightUnavailable(error))return null;
    throw error;
  });
  const terms=verified?.[1],term=terms?.find(row=>row.id===termId),classRow=verified?.[0];
  if(verified&&(!term||!classRow))notFound();
  const parsed=timetableProposal.safeParse({weekday,startsAt,endsAt});
  const proposal=parsed.data??null;
  const valid=proposal&&term?termWeekdays(term).some(day=>String(day.value)===proposal.weekday):false;
  const result=valid&&term&&terms&&proposal?await academicView(observedClassConflicts(token,school.id,scope,term,terms,proposal)):null;
  const overlaps=result?.reviewed.flatMap(({term,collisions})=>collisions.map(period=>({term,period})))??[];
  const shown=Math.min(overlaps.length,30);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private academic scheduling" title="Check timetable class conflicts">
    <p><a className="text-link" href={back}>Back to this timetable</a></p>
    {!term||!classRow?<section className="panel">
      <h2>Could not verify the selected term</h2><p role="status">No timetable availability was established.</p>
      <p><a className="button secondary" href={schoolTimetablePath(school.id,scope,proposal??undefined,true)}>Try checking this selection again</a></p>
    </section>:<>
      <p className="lead">Check a proposed school-local time against saved recurring periods for {classRow.label} · Section {classRow.section} in {term.label} and up to {MAX_PREFLIGHT_TERMS-1} overlapping terms in this academic year.</p>
      <p>The check does not reserve a time or inspect other classes, teacher availability, school-wide room bookings, dated covers or exceptions. The school checks applicable conflicts again when saving.</p>
      <form method="get" className="panel academic-form" aria-label="Check proposed period">
        <input type="hidden" name="year" value={year}/><input type="hidden" name="class" value={cls}/><input type="hidden" name="term" value={termId}/>
        <fieldset className="academic-fields">
          <div><label htmlFor="conflict-weekday">Weekday</label><select id="conflict-weekday" name="weekday" defaultValue={weekday??''} required>
            <option value="" disabled>Choose a weekday</option>
            {termWeekdays(term).map(day=><option key={day.value} value={day.value}>{day.label}</option>)}
          </select></div>
          <div><label htmlFor="conflict-start">Start time at school</label><input id="conflict-start" name="startsAt" type="time" step={60} defaultValue={startsAt} required/></div>
          <div><label htmlFor="conflict-end">End time at school</label><input id="conflict-end" name="endsAt" type="time" step={60} defaultValue={endsAt} required/></div>
        </fieldset>
        <button type="submit" className="button">Check this time</button>
      </form>
      {weekday!==undefined&&!parsed.success&&<p role="alert">End time must be after start time on the same school day.</p>}
      {proposal&&!valid&&<p role="alert">That weekday does not occur within the selected term. Choose a weekday from the term above.</p>}
      {proposal&&result&&<section className="panel" aria-labelledby="class-conflict-result">
        <h2 id="class-conflict-result">{weekdayLabel(proposal.weekday)}, {proposal.startsAt} to {proposal.endsAt}</h2>
        {overlaps.length?<><p role="status">At least one saved period for this class overlaps. Choose another time before scheduling.</p>
          <ul>{overlaps.slice(0,shown).map(({term,period})=><li key={term.id+':'+period.id}>{term.label} · {period.subjectCode} · {period.subjectLabel} ·{' '}
            <time dateTime={period.startsAt}>{period.startsAt}</time> to <time dateTime={period.endsAt}>{period.endsAt}</time></li>)}</ul>
          {overlaps.length>shown&&<p>Only the first {shown} recorded overlaps are displayed.</p>}
        </>:result.complete?<><p role="status">No overlap with a saved period for this class was found within the checked terms. This is not a reservation or full availability check.</p>
          <p><a className="button secondary" href={schoolTimetablePath(school.id,scope,proposal)}>Use these times in the timetable form</a></p>
        </>:<p role="status">Not all relevant term schedules were available within the check limits. No class availability was established.</p>}
        {overlaps.length>0&&!result.complete&&<p>Some relevant terms were not fully checked. More overlaps may exist.</p>}
      </section>}
    </>}
  </HomeworkFrame>;
}
