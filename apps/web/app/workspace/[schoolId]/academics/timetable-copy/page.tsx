import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {academicClasses,academicYears,ApiError} from '../../../../../lib/api';
import {key,sessionToken} from '../../../../../lib/auth';
import {copyClass,copyPath,copyQuery,copyScope,type CopyReview} from '../../../../../lib/reviewed-timetable-copy-contracts';
import {currentCopyManager,listCopyTerms,readCopyReview} from '../../../../../lib/reviewed-timetable-copy-api';
import {sealCopyReview} from '../../../../../lib/reviewed-timetable-copy-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {ConfirmTimetableCopy} from './form';

export const metadata:Metadata={title:'Reviewed timetable term copy',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
const days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
export default async function ReviewedTimetableCopyPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=copyQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const scope=copyClass.safeParse({school:(await params).schoolId,year:query.data.year,cls:query.data.class});
  if(!scope.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const school=await academicView(currentCopyManager(token,scope.data.school));if(!school)notFound();
  const years=(await academicView(academicYears(token,school.id))).filter(y=>y.id===scope.data.year);
  if(years.length!==1)notFound();const year=years[0];
  const classes=(await academicView(academicClasses(token,school.id,year.id))).filter(c=>c.id===scope.data.cls&&c.yearId===year.id);
  if(classes.length!==1)notFound();const selected=classes[0];
  const terms=await academicView(listCopyTerms(token,scope.data).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&[401,403,404].includes(cause.status))throw cause;
    return null;
  }));
  const trustedTerms=terms?.every(t=>year.startsOn<=t.startsOn&&t.endsOn<=year.endsOn)?terms:null;
  const {source,target}=query.data;
  let review:CopyReview|null=null,ticket:string|null=null,unavailable=false;
  if(source&&target){
    const selectedScope=copyScope.parse({...scope.data,source,target});
    const sourceTerm=trustedTerms?.find(t=>t.id===source),targetTerm=trustedTerms?.find(t=>t.id===target);
    if(sourceTerm&&targetTerm){
      review=await readCopyReview(token,selectedScope).catch(()=>null);
      if(review&&(JSON.stringify(review.source)!==JSON.stringify(sourceTerm)||JSON.stringify(review.target)!==JSON.stringify(targetTerm)))review=null;
      if(!await currentCopyManager(token,school.id).catch(()=>null))notFound();
      if(review&&!review.alreadyRecorded)ticket=await sealCopyReview(key(),token,{scope:selectedScope,review});
    }
    unavailable=!review;
  }
  const base='/workspace/'+school.id+'/academics';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Reviewed timetable term copy" caption="Private academic manager view">
    <RevalidatePrivatePage/>
    <p><a className="text-link" href={base+'?'+new URLSearchParams({year:year.id,class:selected.id})}>Back to selected class</a></p>
    <section className="panel" aria-labelledby="copy-scope">
      <h2 id="copy-scope">{selected.label} · {selected.section} · {year.label}</h2>
      <p>Review reuse of one complete timetable within this exact class and year. The server must verify the target term is empty and strictly future before a new copy.</p>
      {!trustedTerms?<p role="alert">Term selection is unavailable. No copy review is available.</p>:trustedTerms.length<2?<p>At least two configured terms in this year are needed for timetable reuse.</p>:
        <form method="get" action={base+'/timetable-copy'} aria-label="Choose exact source and target terms">
          <input type="hidden" name="year" value={year.id}/><input type="hidden" name="class" value={selected.id}/>
          <label>Source term<select name="source" defaultValue={source??''} required><option value="">Choose source term</option>
            {trustedTerms.map(t=><option key={t.id} value={t.id}>{t.label} ({t.startsOn} to {t.endsOn})</option>)}</select></label>
          <label>Target term<select name="target" defaultValue={target??''} required><option value="">Choose target term</option>
            {trustedTerms.map(t=><option key={t.id} value={t.id}>{t.label} ({t.startsOn} to {t.endsOn})</option>)}</select></label>
          <button className="button secondary" type="submit">Review exact timetable copy</button>
        </form>}
      {unavailable&&<p role="alert" className="alert">The exact timetable review is unavailable. The target may be occupied, no longer future, or incompatible; no copy control is shown. Check the existing source and target timetable before trying again.</p>}
    </section>
    {review&&<section className="panel" aria-labelledby="copy-periods">
      <h2 id="copy-periods">{review.alreadyRecorded?'Exact recorded copy':'Reviewed source timetable'}</h2>
      <p>Source: <bdi>{review.source.label}</bdi> ({review.source.startsOn} to {review.source.endsOn})</p>
      <p>Target: <bdi>{review.target.label}</bdi> ({review.target.startsOn} to {review.target.endsOn})</p>
      <p>{review.alreadyRecorded?(review.targetContainsOtherPeriods?'This exact copy is recorded; the target also contains other periods. This is not a complete target timetable.':'This exact copy is recorded; no other target periods were observed.'):'The exact target is available for a new copy at this review. The source is not changed.'}</p>
      <ul className="academic-list">{review.sourcePeriods.map(p=><li key={p.id}><div><bdi>{p.subjectLabel} ({p.subjectCode})</bdi>
        <p>{days[p.weekday-1]} · {p.startsAt} to {p.endsAt}{p.room!==null&&<> · <bdi>{p.room}</bdi></>}</p></div></li>)}</ul>
      <p>{review.sourcePeriods.length} periods. Teacher identities are not displayed. Native compatibility and current authority are checked on confirmation.</p>
    </section>}
    {ticket&&source&&target&&<ConfirmTimetableCopy key={ticket} school={school.id} ticket={ticket} checkHref={copyPath(scope.data,{source,target})}/>}
  </HomeworkFrame>;
}
