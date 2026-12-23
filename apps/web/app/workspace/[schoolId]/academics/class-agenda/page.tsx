import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {academicClasses,academicYears,ApiError} from '../../../../../lib/api';
import {key,sessionToken} from '../../../../../lib/auth';
import {currentHomeworkAgendaAuthority,readClassHomeworkAgenda} from '../../../../../lib/class-homework-agenda-api';
import {mayReadHomeworkAgenda,type ClassHomeworkAgenda} from '../../../../../lib/class-homework-agenda-contracts';
import {ACADEMICS_READ} from '../../../../../lib/contracts';
import {fetchClassAgenda} from '../../../../../lib/class-agenda-api';
import {classAgendaDay,classAgendaQuery,classAgendaRange,classAgendaRangeAllowed,CLASS_AGENDA_DAYS,type ClassAgenda} from '../../../../../lib/class-agenda-contracts';
import {openClassAgenda} from '../../../../../lib/class-agenda-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {arrangeClassAgendaDays,classAgendaLayoutRange,type ClassAgendaLayout} from '../../../../../lib/class-agenda-day-week';
import styles from './agenda.module.css';

export const metadata:Metadata={title:'Staff class agenda',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function agendaFieldDate(input:unknown,year:{startsOn:string;endsOn:string}){
  const day=classAgendaDay.safeParse(input);
  return day.success&&year.startsOn<=day.data&&day.data<=year.endsOn?day.data:undefined;
}

function SchoolDate({value}:{value:string}){return <time dateTime={value}>{value}</time>;}
function CalendarSource({source}:{source:ClassAgenda['calendar']}) {
  return <section className="panel" aria-labelledby="agenda-calendar">
    <h2 id="agenda-calendar">Published calendar</h2>
    {!source?<p>Calendar information is unavailable.</p>:!source.items.length?<p>No published calendar entries for these dates.</p>:<>
      <ul className={styles.items} role="list">{source.items.map(({id,title,kind,startsOn,endsOn})=>
        <li key={'calendar:'+id}><h3>{title}</h3>
          <p>{kind==='CLOSURE'?'Closure':'Event'} · <SchoolDate value={startsOn}/>{startsOn!==endsOn&&<> to <SchoolDate value={endsOn}/></>}</p>
        </li>)}</ul>
      {source.truncated&&<p>Only the first 50 calendar entries are shown. Choose a shorter date range to narrow the results.</p>}
    </>}
  </section>;
}
function ExamSource({source}:{source:ClassAgenda['exams']}) {
  return <section className="panel" aria-labelledby="agenda-exams">
    <h2 id="agenda-exams">Published exams</h2>
    {!source?<p>Exam information is unavailable.</p>:!source.items.length?<p>No published exams for these dates.</p>:<>
      <ul className={styles.items} role="list">{source.items.map(({id,title,examOn,startsAt,endsAt})=>
        <li key={'exams:'+id}><h3>{title}</h3>
          <p><SchoolDate value={examOn}/> · <time dateTime={startsAt}>{startsAt}</time> to <time dateTime={endsAt}>{endsAt}</time></p>
        </li>)}</ul>
      {source.truncated&&<p>Only the first 50 exams are shown. Choose a shorter date range to narrow the results.</p>}
    </>}
  </section>;
}

function HomeworkSource({source}:{source:ClassHomeworkAgenda|null}){
  return <section className="panel" aria-labelledby="agenda-homework">
    <h2 id="agenda-homework">Published homework due dates</h2>
    {!source?<p>Homework due-date information is unavailable.</p>:<>
      <p>School timezone {source.timezone}. Dates only, no due time or learner completion is inferred.</p>
      {!source.items.length?<p>No published homework due dates for these dates.</p>:
        <ul className={styles.items} role="list">{source.items.map(({id,title,dueOn})=>
          <li key={'homework:'+id}><h3>{title}</h3><p>Due <SchoolDate value={dueOn}/></p></li>)}</ul>}
      {source.truncated&&<p>Only the first 50 published homework entries are shown. Choose a shorter date range to narrow the results.</p>}
    </>}
  </section>;
}

function ScopedDays({result,view}:{result:ClassAgenda;view:ClassAgendaLayout}){
  const {calendar,exams,spanning,days}=arrangeClassAgendaDays(result);
  return <section className="panel" aria-labelledby="agenda-day-week">
    <h2 id="agenda-day-week">{view==='day'?'Day view':'Week view'}</h2>
    <p className="hint">This view includes published calendar events, closures and exams only.</p>
    <ul aria-label="Source coverage">
      <li>{calendar==='unavailable'?'Calendar source not available for this workspace.':
        calendar==='limited'?'Calendar source is limited to the first 50 entries for these dates.':'Calendar source checked for these dates.'}</li>
      <li>{exams==='unavailable'?'Exam source not available for this workspace.':
        exams==='limited'?'Exam source is limited to the first 50 entries for these dates.':'Exam source checked for these dates.'}</li>
    </ul>
    {spanning.length>0&&<section aria-labelledby="agenda-spanning">
      <h3 id="agenda-spanning">Entries spanning dates</h3>
      <ul className={styles.items} role="list">{spanning.map(({id,title,kind,from,to})=>
        <li key={id}><h4>{title}</h4><p>{kind==='CLOSURE'?'Closure':'Event'} · <SchoolDate value={from}/>
          {from!==to&&<> to <SchoolDate value={to}/></>} within these dates</p></li>)}</ul>
    </section>}
    {days.map(({date,dated,timed,hasSpan,availability})=><section key={date} aria-labelledby={'agenda-day-'+date}>
      <h3 id={'agenda-day-'+date}><SchoolDate value={date}/></h3>
      {hasSpan&&<p className="hint">See entries spanning dates above.</p>}
      {availability==='verifiedEmpty'&&<p>No published entries from these sources.</p>}
      {availability==='unknown'&&<p>No entries shown; source coverage is incomplete.</p>}
      {(dated.length>0||timed.length>0)&&<ul className={styles.items} role="list">
        {dated.map(({id,title,kind})=><li key={'calendar:'+id}><h4>{title}</h4><p>{kind==='CLOSURE'?'Closure':'Event'} · Date only</p></li>)}
        {timed.map(({id,title,startsAt,endsAt})=><li key={'exam:'+id}><h4>{title}</h4>
          <p>Exam · <time dateTime={startsAt}>{startsAt}</time> to <time dateTime={endsAt}>{endsAt}</time></p></li>)}
      </ul>}
    </section>)}
  </section>;
}

export default async function StaffClassAgendaPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=classAgendaQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(ACADEMICS_READ))notFound();
  const scope=await openClassAgenda(key(),token,school.id,query.data.selection);
  if(!scope)notFound();
  const year=(await academicView(academicYears(token,school.id))).find(({id})=>id===scope.year);
  if(!year)notFound();
  const selected=(await academicView(academicClasses(token,school.id,year.id)))
    .find(({id,yearId})=>id===scope.cls&&yearId===year.id);
  if(!selected)notFound();

  const {from,to,view,on}=query.data;
  const attempted=from!==undefined||to!==undefined;
  const range=classAgendaRange.safeParse({from,to});
  const valid=!view&&attempted&&range.success&&classAgendaRangeAllowed(range.data,year);
  const modeValue=agendaFieldDate(on,year);
  const layoutRange=view&&!attempted?classAgendaLayoutRange(view,on,year):null;
  const invalidLayout=(!!view&&!layoutRange)||(!view&&on!==undefined);
  const selectedRange=invalidLayout?null:layoutRange??(valid&&range.success?range.data:null);
  const fromValue=agendaFieldDate(from,year),toValue=agendaFieldDate(to,year);
  const invalidRange=!view&&attempted&&!valid;
  const pairInvalid=invalidRange&&fromValue!==undefined&&toValue!==undefined;
  const fromInvalid=invalidRange&&(fromValue===undefined||pairInvalid);
  const toInvalid=invalidRange&&(toValue===undefined||pairInvalid);
  let failed=false;
  const result=selectedRange?await academicView(fetchClassAgenda(token,scope,selectedRange).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&[401,403,404].includes(cause.status))throw cause;
    failed=true;return null;
  })):null;
  const showHomework=!!selectedRange&&mayReadHomeworkAgenda(school.permissions);
  let homework:ClassHomeworkAgenda|null=null;
  if(showHomework&&selectedRange){
    const before=await currentHomeworkAgendaAuthority(token,scope.school).catch(()=>null);
    if(!before||await sessionToken()!==token)notFound();
    if(before.homework){
      homework=await readClassHomeworkAgenda(token,scope,selectedRange,result?.timezone).catch(()=>null);
      if(await sessionToken()!==token)notFound();
      const after=await currentHomeworkAgendaAuthority(token,scope.school).catch(()=>null);
      if(!after||await sessionToken()!==token)notFound();
      if(!after.homework)homework=null;
    }
  }
  const base='/workspace/'+school.id+'/academics';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private academic staff view" title="Staff class agenda">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={base+'?'+new URLSearchParams({year:year.id})}>Back to classes in {year.label}</a></p>
    {school.permissions.includes('academics.manage')&&<p><a className="text-link" href={base+'/timetable-copy?'+new URLSearchParams({year:year.id,class:selected.id})}>Review timetable term copy</a></p>}
    {school.permissions.includes('students.read') && <p><a className="text-link"
      href={base+'?'+new URLSearchParams({year:year.id,class:selected.id})}>Back to this class roster</a></p>}
    <section className="panel" aria-labelledby="agenda-dates">
      <h2 id="agenda-dates">{selected.label} · {selected.section}</h2>
      <p>Choose up to {CLASS_AGENDA_DAYS} school-local days in {year.label}: <SchoolDate value={year.startsOn}/> through <SchoolDate value={year.endsOn}/>.</p>
      <form action={base+'/class-agenda'} method="get" className={styles.picker} aria-label="Choose class agenda dates">
        <input type="hidden" name="selection" value={query.data.selection}/>
        <label>First school date<input type="date" name="from" min={year.startsOn} max={year.endsOn} defaultValue={fromValue}
          aria-invalid={fromInvalid||undefined} aria-describedby={fromInvalid?'agenda-range-error':undefined} required/></label>
        <label>Last school date<input type="date" name="to" min={year.startsOn} max={year.endsOn} defaultValue={toValue}
          aria-invalid={toInvalid||undefined} aria-describedby={toInvalid?'agenda-range-error':undefined} required/></label>
        <button type="submit" className="button secondary">Show class agenda</button>
      </form>
      {invalidRange&&<p id="agenda-range-error" role="alert" className="alert">Choose dates in order within this academic year, no more than 31 days inclusive.</p>}
      <form action={base+'/class-agenda'} method="get" className={styles.picker} aria-label="Choose a class agenda day or week">
        <input type="hidden" name="selection" value={query.data.selection}/>
        <label>Day or week start<input type="date" name="on" min={year.startsOn} max={year.endsOn} defaultValue={modeValue}
          aria-invalid={invalidLayout||undefined} aria-describedby={invalidLayout?'agenda-layout-error':undefined} required/></label>
        <button type="submit" className="button secondary" name="view" value="day">Show day</button>
        <button type="submit" className="button secondary" name="view" value="week">Show week</button>
      </form>
      <p className="hint">The week shows up to seven days from the selected date, within this academic year.</p>
      {invalidLayout&&<p id="agenda-layout-error" role="alert" className="alert">Choose only one day or week start within this academic year.</p>}
      {failed&&<p role="alert" className="alert">{homework?'Calendar and exam information could not be loaded for these dates.':'The agenda could not be loaded for these dates. No source results are shown.'}</p>}
    </section>
    {result&&<>
      <p>Showing <SchoolDate value={result.from}/> through <SchoolDate value={result.to}/> in school timezone {result.timezone}. Times are school-local.</p>
      {view?<ScopedDays result={result} view={view}/>:
        <div className={styles.sources}><CalendarSource source={result.calendar}/><ExamSource source={result.exams}/></div>}
    </>}
    {showHomework&&<HomeworkSource source={homework}/>}
  </HomeworkFrame>;
}
