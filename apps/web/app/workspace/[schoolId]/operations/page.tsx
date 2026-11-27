import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {ApiError} from '../../../../lib/api';
import {schoolOperationsCapability,schoolOperationsOverview} from '../../../../lib/school-operations-api';
import {OPERATIONS_READ,operationsDayLabel,operationsPath,operationsQuery,schoolOperationsCards}
  from '../../../../lib/school-operations-contracts';
import {HomeworkFrame} from '../homework/frame';
import {operationsCsvPath} from '../../../../lib/operations-csv-contracts';
import {OperationsCsvDownload} from './download';
import styles from './operations.module.css';

export const metadata:Metadata={title:'School operations overview',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function OperationsOverview({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(OPERATIONS_READ))notFound();
  const {result,clock}=await academicView((async()=>{
    const daysOnly=async()=>({result:null,clock:await schoolOperationsCapability(token,school.id)});
    const filter=operationsQuery.safeParse(await searchParams);
    if(!filter.success)return daysOnly();
    try{
      const result=await schoolOperationsOverview(token,school.id,filter.data.day);
      return {result,clock:result};
    }catch(error){
      if(filter.data.day&&error instanceof ApiError&&error.status===400)return daysOnly();
      throw error;
    }
  })());
  const cards=result?schoolOperationsCards(result):[];
  const base=operationsPath(school.id);
  const numbers=new Intl.NumberFormat('en');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="School operations overview" caption="Private school summary">
    <p className="lead">Current totals for the areas you can access. The date filter changes attendance only.</p>
    <p>School date: <time dateTime={clock.schoolToday}>{operationsDayLabel(clock.schoolToday)}</time> · {clock.timezone}.</p>
    {result?.attendance&&<section className={'panel '+styles.filter} aria-labelledby="operations-date">
      <h2 id="operations-date">Attendance date</h2>
      <p id="operations-date-help">Choose a school-local date between <time dateTime={result.earliestAttendanceDay}>{operationsDayLabel(result.earliestAttendanceDay)}</time>
        {' and '}<time dateTime={result.schoolToday}>{operationsDayLabel(result.schoolToday)}</time>, inclusive.</p>
      <form className={styles.filterForm} action={base} method="get" aria-label="Choose attendance date">
        <label htmlFor="operations-day-input">School-local attendance day
          <input id="operations-day-input" name="day" type="date" required min={result.earliestAttendanceDay} max={result.schoolToday}
            defaultValue={result.attendanceDay} aria-describedby="operations-date-help"/>
        </label>
        <button className="button primary" type="submit">Show attendance</button>
        {(result.attendanceDay!==result.schoolToday)&&<a className="button secondary" href={base}>Use school today</a>}
      </form>
    </section>}
    {result&&cards.length>0&&<div><OperationsCsvDownload url={operationsCsvPath(school.id,result.attendanceDay)}
      schoolToday={result.schoolToday} day={result.attendanceDay}/></div>}
    {!result&&<p className="alert" role="alert">The requested attendance date is unavailable. The school-local range is{' '}
      <time dateTime={clock.earliestAttendanceDay}>{operationsDayLabel(clock.earliestAttendanceDay)}</time> to{' '}
      <time dateTime={clock.schoolToday}>{operationsDayLabel(clock.schoolToday)}</time>, inclusive. No totals are shown.{' '}
      <a href={base}>Reset dashboard date</a></p>}
    {result&&cards.length>0?<div className={styles.cards}>
      {cards.map(card=><section key={card.id} className={'panel '+styles.card} aria-labelledby={'operations-'+card.id}>
        <h2 id={'operations-'+card.id}>{card.title}</h2>
        {card.id==='attendance'&&<p className={styles.date}><time dateTime={result.attendanceDay}>{operationsDayLabel(result.attendanceDay)}</time></p>}
        <p>{card.detail}</p>
        <dl className={styles.metrics}>{card.metrics.map(metric=><div key={metric.label}>
          <dt>{metric.label}</dt><dd>{numbers.format(metric.count)}</dd>
        </div>)}</dl>
      </section>)}
    </div>:result&&<section className={'panel '+styles.card} aria-labelledby="no-operation-summaries">
      <h2 id="no-operation-summaries">No summaries available</h2>
      <p>There are no operational summaries to display in this workspace with your current access.</p>
    </section>}
  </HomeworkFrame>;
}
