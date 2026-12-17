import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { key } from '../../../../../lib/auth';
import { canReadTermCalendar } from '../../../../../lib/term-calendar-contracts';
import { openYearAgendaNext, readYearAgendaBasis, readYearAgendaPage, signYearAgendaNext } from '../../../../../lib/year-agenda-api';
import { YearAgendaUnavailable, yearAgendaPath, yearAgendaQuery, yearAgendaWindow } from '../../../../../lib/year-agenda-contracts';
import { HomeworkFrame } from '../../homework/frame';

export const metadata:Metadata={title:'Academic-year agenda',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const state={DRAFT:'Draft',PUBLISHED:'Published',CANCELLED:'Cancelled'} as const;
const transient=(error:unknown)=>error instanceof YearAgendaUnavailable||
  (error instanceof ApiError&&[429,502,503,504].includes(error.status))||
  (error instanceof DOMException&&['TimeoutError','AbortError'].includes(error.name));
export default async function AcademicYearAgenda({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=yearAgendaQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!canReadTermCalendar(school.permissions))notFound();
  const {year:selected,window:index=0,page}=query.data;
  const curriculum='/workspace/'+school.id+'/curriculum?'+new URLSearchParams({year:selected});
  const href=(target:number,cursor?:string)=>yearAgendaPath(school.id,selected,target,cursor);
  const unavailable=(message:string)=><HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Academic-year agenda" caption="Private school calendar">
    <p role="alert">{message} No calendar records are shown.</p>
    <p><a href={href(index,page)}>Check this exact agenda page again</a></p>
    <p><a href={curriculum}>Back to academic-year curriculum</a></p>
  </HomeworkFrame>;
  let year;
  try{year=await academicView(readYearAgendaBasis(token,school.id,selected));}
  catch(error){
    if(transient(error))return unavailable('The configured academic year could not be verified.');
    throw error;
  }
  if(!year)notFound();
  const window=yearAgendaWindow(year,index);
  if(!window)notFound();
  const scope={school:school.id,year:year.id,yearStart:year.startsOn,yearEnd:year.endsOn,from:window.from,to:window.to};
  const after=page?await openYearAgendaNext(key(),token,scope,page):undefined;
  if(after===null)notFound();
  let records;
  try{records=await academicView(readYearAgendaPage(token,scope,after));}
  catch(error){
    if(transient(error))return unavailable('This academic-year calendar page could not be verified.');
    throw error;
  }
  const next=records.nextAfter?await signYearAgendaNext(key(),token,scope,records.nextAfter):undefined;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Academic-year agenda" caption={year.label}>
    <p><a href={curriculum}>Back to academic-year curriculum</a></p>
    <section className="panel" aria-labelledby="year-agenda-heading">
      <h2 id="year-agenda-heading">{year.label}</h2>
      <p>School-local dates: <time dateTime={window.from}>{window.from}</time> to <time dateTime={window.to}>{window.to}</time>, inclusive.</p>
      <p className="hint">Only events and closures recorded for this academic year are shown, including dates outside its terms. Other academic years and records from other modules are not shown.</p>
      {(window.previous||window.next)&&<nav className="workspace-tools" aria-label="Academic-year date windows">
        {window.previous&&<a href={href(index-1)}>Previous date window</a>}
        {window.next&&<a href={href(index+1)}>Next date window</a>}
      </nav>}
      {records.items.length?<ul className="academic-list">{records.items.map(item=><li key={item.id}>
        <strong>{item.title}</strong><p>{item.kind==='CLOSURE'?'Closure':'Event'} · {item.audience} · {state[item.state]}</p>
        <p><time dateTime={item.startsOn}>{item.startsOn}</time> to <time dateTime={item.endsOn}>{item.endsOn}</time></p>
      </li>)}</ul>:<p>{next?'No records for this academic year on this page. You can check the next page.':
        'No records for this academic year on this page.'}</p>}
      {(page||next)&&<nav className="pagination" aria-label="Academic-year agenda pages">
        {page&&<a href={href(index)}>First page in this window</a>}
        {next&&<a href={href(index,next)}>Next page</a>}
      </nav>}
    </section>
  </HomeworkFrame>;
}
