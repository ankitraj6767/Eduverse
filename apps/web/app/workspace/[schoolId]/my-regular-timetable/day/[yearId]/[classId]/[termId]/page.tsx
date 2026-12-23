import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {RetainedReportGuard} from '../../../../../my-report-cards/print-controls';
import {ApiError} from '../../../../../../../../lib/api';
import {sessionToken} from '../../../../../../../../lib/auth';
import {currentTeacherDayAuthority,readTeacherDay} from '../../../../../../../../lib/own-teacher-day-api';
import {teacherDayScope,teacherDayQuery,teacherDayPagePath,type TeacherDayResult} from '../../../../../../../../lib/own-teacher-day-contracts';
export const metadata:Metadata={title:'My recorded regular periods by date',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function OwnTeacherDayPage({params,searchParams}:{params:Promise<{schoolId:string;yearId:string;classId:string;termId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const scope=teacherDayScope.safeParse(await params);if(!scope.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const query=await searchParams,requested=Object.keys(query).length>0,selection=teacherDayQuery.safeParse(query);
 let authority=await currentTeacherDayAuthority(token,scope.data).catch(()=>null);
 if(!authority||await sessionToken()!==token)notFound();
 let result:TeacherDayResult|null=null,failed=false;
 if(selection.success){
  const {on}=selection.data;
  if(on<authority.assignment.startsOn||on>authority.assignment.endsOn)failed=true;
  else try{result=await readTeacherDay(token,scope.data,on,authority.assignment);}catch(error){
    if(error instanceof ApiError&&error.status===401)redirect('/workspace');
    if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
    failed=true;
  }
  if(await sessionToken()!==token)notFound();
  const fresh=await currentTeacherDayAuthority(token,scope.data).catch(()=>null);
  if(!fresh||await sessionToken()!==token)notFound();
  if(fresh.assignment.startsOn!==authority.assignment.startsOn||fresh.assignment.endsOn!==authority.assignment.endsOn){result=null;failed=true;}
  authority=fresh;
 }
 const s=scope.data,back='/workspace/'+s.schoolId+'/my-regular-timetable?'+new URLSearchParams({year:s.yearId,class:s.classId,term:s.termId});
 return <div className="page-shell"><RetainedReportGuard/><main className="workspace-main" id="content">
 <nav className="breadcrumb" aria-label="Breadcrumb"><a href={back}>Back to my regular periods</a></nav>
 <h1>My recorded regular periods by date</h1>
 <p>{authority.assignment.label} · {authority.assignment.section} · {authority.assignment.yearLabel}</p>
 <p>Only your recurring periods for this assigned class and selected term are projected onto one explicit school-local date. This is not a complete school-wide schedule or evidence of publication, lesson delivery, closures, substitutions or attendance.</p>
 <p><a className="button secondary" href={teacherDayPagePath(s)+'/today'}>Check school today for this class and term</a></p>
 <form method="get" action={teacherDayPagePath(s)} className="panel" aria-label="Choose a school-local date">
  <label>School-local date <input name="on" type="date" required min={authority.assignment.startsOn} max={authority.assignment.endsOn} defaultValue={selection.data?.on}/></label>
  <button type="submit" className="button primary">Check regular periods</button>
 </form>
 {requested&&!selection.success&&<p role="alert">Choose one valid school-local date. No timetable was requested.</p>}
 {failed&&<p role="status">The exact assigned class, term and date could not be verified. No periods are shown.</p>}
 {result&&<section className="panel" aria-labelledby="teacher-day-result">
 <h2 id="teacher-day-result">Recorded regular periods for <time dateTime={result.on}>{result.on}</time></h2>
 <p>Selected term: <time dateTime={result.termStartsOn}>{result.termStartsOn}</time> to <time dateTime={result.termEndsOn}>{result.termEndsOn}</time></p>
 {result.regularPeriods.length?<ul className="academic-list">{result.regularPeriods.map(p=><li key={p.id}>
 <strong>{p.subjectLabel} ({p.subjectCode})</strong> <span><time dateTime={p.startsAt}>{p.startsAt}</time>–<time dateTime={p.endsAt}>{p.endsAt}</time></span>
 </li>)}</ul>:<p>No own regular periods were returned for this exact class, term and date. This does not establish that you have no other scheduled duties.</p>}
 </section>}
 </main></div>;
}
