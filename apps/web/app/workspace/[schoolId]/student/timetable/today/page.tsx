import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../lib/api';
import {sessionToken} from '../../../../../../lib/auth';
import {currentLearnerTodayAuthority,readLearnerToday,type LearnerTodayResult} from '../../../../../../lib/learner-today-timetable-api';
import {learnerDayPagePath} from '../../../../../../lib/learner-day-timetable';
import {RetainedReportGuard} from '../../../my-report-cards/print-controls';
export const metadata:Metadata={title:'My recorded regular periods for school today',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function LearnerTodayPage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 if(Object.keys(await searchParams).length)notFound();
 const {schoolId}=await params,token=await sessionToken();if(!token)redirect('/workspace');
 const initial=await currentLearnerTodayAuthority(token,schoolId).catch(()=>null);
 if(!initial||await sessionToken()!==token)notFound();
 let result:LearnerTodayResult|null=null;
 try{result=await readLearnerToday(token,schoolId);}catch(error){
  if(error instanceof ApiError&&error.status===401)redirect('/workspace');
 }
 const current=await currentLearnerTodayAuthority(token,schoolId).catch(()=>null);
 if(!current||await sessionToken()!==token)notFound();
 if(current.own.displayName!==initial.own.displayName)result=null;
 return <div className="page-shell"><RetainedReportGuard/><main id="content" className="workspace-main">
 <nav className="breadcrumb" aria-label="Breadcrumb"><a href={learnerDayPagePath(schoolId)}>Choose another school-local date</a></nav>
 <h1>My recorded regular periods for school today</h1>
 <p>The school server selects its current local date. This checks your recorded recurring pattern, not publication, a complete daily schedule, closures, substitutions, exams, attendance or teaching that took place.</p>
 {result?<section className="panel" aria-labelledby="learner-today">
 <h2 id="learner-today">Recorded regular periods</h2>
 <p>Server-selected school-local date: <time dateTime={result.on}>{result.on}</time></p>
 {result.regularPeriods.length?<ul className="academic-list">{result.regularPeriods.map(p=><li key={p.id}>
  <strong>{p.subjectLabel} ({p.subjectCode})</strong> <span><time dateTime={p.startsAt}>{p.startsAt}</time> to <time dateTime={p.endsAt}>{p.endsAt}</time></span>
 </li>)}</ul>:<p>No regular periods were returned for this exact date. This does not establish a complete timetable or absence.</p>}
 </section>:<p role="status">The exact school-local date and current regular periods could not be verified. No periods are shown.</p>}
 <p><a className="text-link" href={learnerDayPagePath(schoolId)+'/today'}>Check school today again</a></p>
 </main></div>;
}
