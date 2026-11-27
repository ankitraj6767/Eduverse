import type {Metadata} from 'next';
import {calendarDay} from '../../../../lib/calendar-event-contracts';
import {latestSubstitutionDay,staffSubstitutionPath,substitutionPeriod} from '../../../../lib/staff-substitution-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffSubstitutionAccess} from './access';

export const metadata:Metadata={title:'Staff teacher substitutions',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffTeacherSubstitutions({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const {school,caps,grants}=await staffSubstitutionAccess((await params).schoolId);
  const query=await searchParams,period=substitutionPeriod.safeParse(query),date=calendarDay.safeParse(query.date);
  const hasQuery=['year','cls','term','period','date'].some(field=>query[field]!==undefined);
  const canOpen=grants.canRead||grants.canDraft;
  const base=staffSubstitutionPath(school.id);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Manual timetable" title="Staff teacher substitutions">
    <p className="lead">Choose an exact existing manual timetable period and one school-local date. No teacher is automatically assigned, no HR or leave details are shown,
      and nothing is sent outside Eduverse.</p>
    <p>School date: {caps.schoolToday} · Current timezone: {caps.timezone}</p>
    {grants.canPublish&&!grants.canRead&&<p>Confirming or cancelling published cover here requires review of the exact saved record.
      This account cannot read it; no record lookup or publication controls are available.</p>}
    {canOpen&&<section className="panel" aria-labelledby="known-period">
      <h2 id="known-period">Open a known manual period and date</h2>
      <p>Use identifiers from the exact existing period. This form does not search unrelated classes, schedules or staff.</p>
      <form action={base} method="get" className={styles.form}>
        <label>Academic year ID<input name="year" maxLength={36} required autoComplete="off" defaultValue={period.data?.year}/></label>
        <label>Class ID<input name="cls" maxLength={36} required autoComplete="off" defaultValue={period.data?.cls}/></label>
        <label>Academic term ID<input name="term" maxLength={36} required autoComplete="off" defaultValue={period.data?.term}/></label>
        <label>Manual period ID<input name="period" maxLength={36} required autoComplete="off" defaultValue={period.data?.period}/></label>
        <label>School-local date<input name="date" type="date" required defaultValue={date.data??caps.schoolToday}
          min={grants.canRead?'1900-01-01':caps.schoolToday} max={grants.canRead?'9999-12-31':latestSubstitutionDay(caps.schoolToday)}/></label>
        <button type="submit" className="button secondary">Check known period and date</button>
      </form>
      {hasQuery&&(!period.success||query.date!==undefined&&!date.success)&&<p role="alert">Enter the exact period IDs and a valid date.</p>}
      {period.success&&date.success&&<p><a href={staffSubstitutionPath(school.id,{...period.data,date:date.data})}>Open this dated manual period</a></p>}
    </section>}
  </HomeworkFrame>;
}
