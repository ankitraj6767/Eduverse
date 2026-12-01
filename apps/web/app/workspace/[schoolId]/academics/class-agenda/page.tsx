import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {academicClasses,academicYears,ApiError} from '../../../../../lib/api';
import {key} from '../../../../../lib/auth';
import {ACADEMICS_READ} from '../../../../../lib/contracts';
import {fetchClassAgenda} from '../../../../../lib/class-agenda-api';
import {classAgendaDay,classAgendaQuery,classAgendaRange,classAgendaRangeAllowed,CLASS_AGENDA_DAYS,type ClassAgenda} from '../../../../../lib/class-agenda-contracts';
import {openClassAgenda} from '../../../../../lib/class-agenda-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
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

  const {from,to}=query.data;
  const attempted=from!==undefined||to!==undefined;
  const range=classAgendaRange.safeParse({from,to});
  const valid=attempted&&range.success&&classAgendaRangeAllowed(range.data,year);
  const fromValue=agendaFieldDate(from,year),toValue=agendaFieldDate(to,year);
  const invalidRange=attempted&&!valid;
  const pairInvalid=invalidRange&&fromValue!==undefined&&toValue!==undefined;
  const fromInvalid=invalidRange&&(fromValue===undefined||pairInvalid);
  const toInvalid=invalidRange&&(toValue===undefined||pairInvalid);
  let failed=false;
  const result=valid&&range.success?await academicView(fetchClassAgenda(token,scope,range.data).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&[401,403,404].includes(cause.status))throw cause;
    failed=true;return null;
  })):null;
  const base='/workspace/'+school.id+'/academics';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private academic staff view" title="Staff class agenda">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={base+'?'+new URLSearchParams({year:year.id})}>Back to classes in {year.label}</a></p>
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
      {failed&&<p role="alert" className="alert">The agenda could not be loaded for these dates. No source results are shown.</p>}
    </section>
    {result&&<>
      <p>Showing <SchoolDate value={result.from}/> through <SchoolDate value={result.to}/> in school timezone {result.timezone}. Times are school-local.</p>
      <div className={styles.sources}><CalendarSource source={result.calendar}/><ExamSource source={result.exams}/></div>
    </>}
  </HomeworkFrame>;
}
