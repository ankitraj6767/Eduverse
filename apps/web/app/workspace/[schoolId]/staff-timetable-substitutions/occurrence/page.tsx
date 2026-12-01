import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import {getSubstitutionCandidates,getSubstitutionContext,getSubstitutionRecords} from '../../../../../lib/staff-substitution-api';
import {staffSubstitutionPath,SUBSTITUTION_PAGE,substitutionCursors,substitutionLabel,substitutionOccurrence} from '../../../../../lib/staff-substitution-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffSubstitutionAccess} from '../access';
import {ProposeTeacherCover} from '../forms';

export const metadata:Metadata={title:'Exact dated timetable occurrence',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffSubstitutionOccurrence({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const raw=await searchParams,selection=substitutionOccurrence.safeParse(raw),cursors=substitutionCursors.safeParse(raw);
  if(!selection.success||!cursors.success)notFound();
  const {school,token,grants}=await staffSubstitutionAccess((await params).schoolId);
  if(!grants.canRead&&!grants.canDraft)notFound();
  const scope={school:school.id,...selection.data};
  const context=await academicView(getSubstitutionContext(token,scope));
  const {coverAfter,candidateAfter}=cursors.data;
  const [records,candidates]=await Promise.all([
    grants.canRead?academicView(getSubstitutionRecords(token,scope,coverAfter)):null,
    grants.canDraft&&context.canDraftHere?academicView(getSubstitutionCandidates(token,scope,candidateAfter).catch(cause=>{
      if(cause instanceof ApiError&&(cause.status===400||cause.status===409))return null;
      throw cause;
    })):null,
  ]);
  const seen=records?.slice(0,SUBSTITUTION_PAGE),options=candidates?.slice(0,SUBSTITUTION_PAGE);
  const lastRecord=seen?.at(-1),lastCandidate=options?.at(-1);
  const picker=staffSubstitutionPath(school.id)+'?'+new URLSearchParams(selection.data);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Manual timetable" title="Exact dated timetable occurrence">
    <p><a href={picker}>Change the manual period or date</a></p>
    <section className="panel" aria-labelledby="exact-period-heading">
      <h2 id="exact-period-heading">{context.classLabel} · {context.subjectLabel}</h2>
      <p>{context.coverOn} · {context.startsAt} to {context.endsAt} ({context.timezone})</p>
      <p>Manual period {scope.period}. Changes affect only this occurrence, not the repeating timetable.</p>
    </section>
    {records&&<section className="panel" aria-labelledby="occurrence-substitutions">
      <h2 id="occurrence-substitutions">Substitutions for this occurrence</h2>
      {seen?.length?<ul className={styles.items}>{seen.map(row=><li className={styles.item} key={row.id}>
        <a href={staffSubstitutionPath(school.id,scope,row.id,{coverAfter,candidateAfter:candidates?candidateAfter:undefined})}>
          {row.candidateLabel} · {substitutionLabel[row.state]}</a>
        <p>Recorded school timezone: {row.timezone} · Revision {row.revision}</p>
      </li>)}</ul>:<p>No substitution records on this page.</p>}
      {(coverAfter||(lastRecord&&records.length>SUBSTITUTION_PAGE))&&<nav className="pagination" aria-label="Exact substitution records pages">
        {coverAfter&&<a href={staffSubstitutionPath(school.id,scope,undefined,{candidateAfter})}>First records page</a>}
        {lastRecord&&records.length>SUBSTITUTION_PAGE&&<a href={staffSubstitutionPath(school.id,scope,undefined,{coverAfter:lastRecord.id,candidateAfter})}>Next records page</a>}
      </nav>}
    </section>}
    {grants.canDraft&&<section className="panel" aria-labelledby="propose-review">
      <h2 id="propose-review">Propose teacher cover</h2>
      {options?.length?<ProposeTeacherCover scope={scope} context={context} candidates={options} after={candidateAfter} canRead={grants.canRead}/>:
        candidates?<p>No eligible opted-in teachers on this page.</p>:
          <p>This occurrence is not available for new cover proposals. Check the school date, period start and closures.</p>}
      {(candidateAfter||(lastCandidate&&candidates&&candidates.length>SUBSTITUTION_PAGE))&&<nav className="pagination" aria-label="Opted-in candidate pages">
        {candidateAfter&&<a href={staffSubstitutionPath(school.id,scope,undefined,{coverAfter})}>First candidates page</a>}
        {lastCandidate&&candidates&&candidates.length>SUBSTITUTION_PAGE&&
          <a href={staffSubstitutionPath(school.id,scope,undefined,{coverAfter,candidateAfter:lastCandidate.id})}>Next candidates page</a>}
      </nav>}
    </section>}
  </HomeworkFrame>;
}
