import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {RetainedReportGuard} from '../../../../../../my-report-cards/print-controls';
import {ApiError} from '../../../../../../../../../lib/api';
import {key,sessionToken} from '../../../../../../../../../lib/auth';
import {LESSON_ASSIGNED,dateIsInLessonPeriod} from '../../../../../../../../../lib/dated-lesson-plan-contracts';
import {currentOriginalLessonAuthority} from '../../../../../../../../../lib/original-lesson-api';
import {originalLessonPath,sealOriginalLesson} from '../../../../../../../../../lib/original-lesson-ticket';
import {currentTeacherTodayAuthority,readTeacherToday} from '../../../../../../../../../lib/own-teacher-today-api';
import {teacherDayScope,teacherDayPagePath,type TeacherDayResult} from '../../../../../../../../../lib/own-teacher-day-contracts';
export const metadata:Metadata={title:'My recorded regular periods for school today',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function OwnTeacherTodayPage({params,searchParams}:{params:Promise<{schoolId:string;yearId:string;classId:string;termId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 if(Object.keys(await searchParams).length)notFound();
 const scope=teacherDayScope.safeParse(await params);if(!scope.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const authority=await currentTeacherTodayAuthority(token,scope.data).catch(()=>null);
 if(!authority||await sessionToken()!==token)notFound();
 let result:TeacherDayResult|null=null;
 try{result=await readTeacherToday(token,scope.data,authority.assignment);}catch(error){
  if(error instanceof ApiError&&error.status===401)redirect('/workspace');
 }
 let fresh=await currentTeacherTodayAuthority(token,scope.data).catch(()=>null);
 if(!fresh||await sessionToken()!==token)notFound();
 if(fresh.assignment.startsOn!==authority.assignment.startsOn||fresh.assignment.endsOn!==authority.assignment.endsOn)result=null;
 // The daily projection proves own recurrence, not a write right. Reuse the
 // existing original-assignment author entry only for the independently
 // granted, exact same school/class/year and the server-selected day.
 const originalLinks=new Map<string,string>();
 if(result?.regularPeriods.length&&fresh.school.permissions.includes(LESSON_ASSIGNED)){
  const s=scope.data,lessonAuthority=await currentOriginalLessonAuthority(token,{school:s.schoolId,year:s.yearId,cls:s.classId}).catch(()=>null);
  if(await sessionToken()!==token)notFound();
  if(lessonAuthority&&lessonAuthority.assignment.startsOn===fresh.assignment.startsOn&&lessonAuthority.assignment.endsOn===fresh.assignment.endsOn){
   for(const row of result.regularPeriods){
    const period={school:s.schoolId,year:s.yearId,cls:s.classId,term:s.termId,period:row.id,
     startsOn:result.termStartsOn,endsOn:result.termEndsOn,weekday:row.weekday};
    if(!dateIsInLessonPeriod(result.on,period))continue;
    try{originalLinks.set(row.id,originalLessonPath(s.schoolId,await sealOriginalLesson(key(),token,{kind:'period',period}),result.on));}
    catch{/* No author link when the exact selection cannot be sealed. */}
   }
  }
  // Reprove the original visible daily authority after all awaited link work.
  // Revoking only the author grant hides links without changing regular access.
  const final=await currentTeacherTodayAuthority(token,s).catch(()=>null);
  if(!final||await sessionToken()!==token)notFound();
  if(final.assignment.startsOn!==fresh.assignment.startsOn||final.assignment.endsOn!==fresh.assignment.endsOn)result=null;
  if(!result||!final.school.permissions.includes(LESSON_ASSIGNED))originalLinks.clear();
  fresh=final;
 }
 const back=teacherDayPagePath(scope.data);
 return <div className="page-shell"><RetainedReportGuard/><main className="workspace-main" id="content">
 <nav className="breadcrumb" aria-label="Breadcrumb"><a href={back}>Choose another school-local date</a></nav>
 <h1>My recorded regular periods for school today</h1>
 <p>{fresh.assignment.label} · {fresh.assignment.section} · {fresh.assignment.yearLabel}</p>
 <p>The school server selects its current local date. Only your own recurring periods for this exact assigned class and selected term are shown. This is not a complete daily or school-wide schedule, publication, actual lesson delivery, closures, substitutions or attendance evidence.</p>
 {result?<section className="panel" aria-labelledby="teacher-today-result">
  <h2 id="teacher-today-result">Recorded regular periods</h2>
  <p>Server-selected school-local date: <time dateTime={result.on}>{result.on}</time></p>
  <p>Selected term: <time dateTime={result.termStartsOn}>{result.termStartsOn}</time> to <time dateTime={result.termEndsOn}>{result.termEndsOn}</time></p>
  {result.regularPeriods.length?<ul className="academic-list">{result.regularPeriods.map(p=><li key={p.id}>
   <strong>{p.subjectLabel} ({p.subjectCode})</strong> <span><time dateTime={p.startsAt}>{p.startsAt}</time>–<time dateTime={p.endsAt}>{p.endsAt}</time></span>
   {originalLinks.has(p.id)&&<a className="text-link" href={originalLinks.get(p.id)}>Plan this original assigned lesson for school today</a>}
  </li>)}</ul>:<p>No own regular periods were returned for this exact class, term and school-selected date. This does not establish that you have no other scheduled duties.</p>}
 </section>:<p role="status">The exact school-local date, assigned class and term could not be verified. No periods are shown.</p>}
 <p><a href={back+'/today'}>Check school today again</a></p>
 </main></div>;
}
