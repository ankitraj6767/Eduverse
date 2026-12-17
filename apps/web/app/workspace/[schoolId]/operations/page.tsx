import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {ApiError} from '../../../../lib/api';
import {schoolOperationsCapability,schoolOperationsDashboardOverview} from '../../../../lib/school-operations-api';
import {OPERATIONS_READ,operationsArea,operationsDayLabel,operationsPath,operationsQuery,schoolOperationsCards}
  from '../../../../lib/school-operations-contracts';
import {LIBRARY_MANAGE,LIBRARY_READ} from '../../../../lib/staff-library-contracts';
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
  const search=await searchParams;
  const selected=operationsArea.optional().safeParse(search.area);
  if(!selected.success)notFound();
  const area=selected.data;
  const {result,clock,verifiedLibraryInventory}=await academicView((async()=>{
    const daysOnly=async()=>({result:null,clock:await schoolOperationsCapability(token,school.id),verifiedLibraryInventory:false});
    const filter=operationsQuery.safeParse(search);
    if(!filter.success)return daysOnly();
    try{
      const overview=await schoolOperationsDashboardOverview(token,school.id,filter.data.day);
      return {...overview,clock:overview.result};
    }catch(error){
      if(filter.data.day&&error instanceof ApiError&&error.status===400)return daysOnly();
      throw error;
    }
  })());
  const available=result?schoolOperationsCards(result):[];
  const cards=area?available.filter(card=>card.id===area):available;
  const base=operationsPath(school.id);
  // Link only from an authorized focused card; the destination independently checks Library and its native grant.
  const libraryInventoryPath=area==='library-inventory'&&verifiedLibraryInventory&&
    (school.permissions.includes(LIBRARY_READ)||school.permissions.includes(LIBRARY_MANAGE))
    ? '/workspace/'+school.id+'/library/inventory-summary' : null;
  // The department filter is a projection only. Native overview still checks each current grant.
  // Pin even school today for focus links; only the explicit reset follows a later date.
  const selectedDay=result?.attendanceDay;
  const allAreas=operationsPath(school.id,selectedDay);
  const numbers=new Intl.NumberFormat('en');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="School operations overview" caption="Private school summary">
    <p className="lead">Current totals for the areas you can access. The date filter changes attendance only.</p>
    <p>School date: <time dateTime={clock.schoolToday}>{operationsDayLabel(clock.schoolToday)}</time> · {clock.timezone}.</p>
    {result&&available.length>0&&<nav className="workspace-tools" aria-label="Operations report areas">
      <a className="button secondary" href={allAreas} aria-current={!area?'page':undefined}>All available areas</a>
      {available.map(card=><a key={card.id} className="button secondary"
        href={operationsPath(school.id,selectedDay,card.id)} aria-current={area===card.id?'page':undefined}>
        {card.title} report
      </a>)}
    </nav>}
    {result?.attendance&&(!area||area==='attendance')&&<section className={'panel '+styles.filter} aria-labelledby="operations-date">
      <h2 id="operations-date">Attendance date</h2>
      <p id="operations-date-help">Choose a school-local date between <time dateTime={result.earliestAttendanceDay}>{operationsDayLabel(result.earliestAttendanceDay)}</time>
        {' and '}<time dateTime={result.schoolToday}>{operationsDayLabel(result.schoolToday)}</time>, inclusive.</p>
      <form className={styles.filterForm} action={base} method="get" aria-label="Choose attendance date">
        {area&&<input type="hidden" name="area" value={area}/>}
        <label htmlFor="operations-day-input">School-local attendance day
          <input id="operations-day-input" name="day" type="date" required min={result.earliestAttendanceDay} max={result.schoolToday}
            defaultValue={result.attendanceDay} aria-describedby="operations-date-help"/>
        </label>
        <button className="button primary" type="submit">Show attendance</button>
        {(result.attendanceDay!==result.schoolToday)&&<a className="button secondary" href={operationsPath(school.id,undefined,area)}>Use school today</a>}
      </form>
    </section>}
    {result&&!area&&cards.length>0&&<div><OperationsCsvDownload url={operationsCsvPath(school.id,result.attendanceDay)}
      schoolToday={result.schoolToday} day={result.attendanceDay}/></div>}
    {!result&&<p className="alert" role="alert">The requested attendance date is unavailable. The school-local range is{' '}
      <time dateTime={clock.earliestAttendanceDay}>{operationsDayLabel(clock.earliestAttendanceDay)}</time> to{' '}
      <time dateTime={clock.schoolToday}>{operationsDayLabel(clock.schoolToday)}</time>, inclusive. No totals are shown.{' '}
      <a href={operationsPath(school.id,undefined,area)}>Reset dashboard date</a></p>}
    {result&&cards.length>0?<div className={styles.cards}>
      {cards.map(card=><section key={card.id} className={'panel '+styles.card} aria-labelledby={'operations-'+card.id}>
        <h2 id={'operations-'+card.id}>{card.title}</h2>
        {card.id==='attendance'&&<p className={styles.date}><time dateTime={result.attendanceDay}>{operationsDayLabel(result.attendanceDay)}</time></p>}
        <p>{card.detail}</p>
        <dl className={styles.metrics}>{card.metrics.map(metric=><div key={metric.label}>
          <dt>{metric.label}</dt><dd>{numbers.format(metric.count)}</dd>
        </div>)}</dl>
        {card.id==='library-inventory'&&libraryInventoryPath&&<div>
          <p>The full inventory summary includes all title states and retired physical copies. It does not show borrowing activity.</p>
          <a className="button secondary" href={libraryInventoryPath}>Open full library inventory summary</a>
        </div>}
      </section>)}
    </div>:result&&<section className={'panel '+styles.card} aria-labelledby="no-operation-summaries">
      <h2 id="no-operation-summaries">{area?'Report area unavailable':'No summaries available'}</h2>
      {area?<><p>No totals are shown for this report area. Choose an area available with your current access.</p>
        <a href={allAreas}>Return to all available areas</a></>:
        <p>There are no operational summaries to display in this workspace with your current access.</p>}
    </section>}
  </HomeworkFrame>;
}
