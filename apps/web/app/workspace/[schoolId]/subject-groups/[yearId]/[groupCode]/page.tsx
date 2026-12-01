import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {getSubjectGroup,getSubjectGroupCatalog} from '../../../../../../lib/subject-group-api';
import {subjectGroupExactScope,subjectGroupPath,type SubjectGroupExactScope} from '../../../../../../lib/subject-group-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {subjectGroupYearAccess} from '../../access';
import {SubjectGroupEditor,SubjectGroupRetirement} from '../../forms';

export const metadata:Metadata={title:'Exact subject group',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactSubjectGroup({params}:{params:Promise<SubjectGroupExactScope>}){
  const exact=subjectGroupExactScope.safeParse(await params);
  if(!exact.success)notFound();
  const {school,token,year,manage}=await subjectGroupYearAccess(exact.data.schoolId,exact.data.yearId);
  const row=await academicView(getSubjectGroup(token,exact.data));
  const canChange=manage&&row.state==='ACTIVE'&&row.revision<Number.MAX_SAFE_INTEGER;
  const scope={schoolId:school.id,yearId:year.id};
  const catalog=canChange?await academicView(getSubjectGroupCatalog(token,scope)).catch((cause:unknown)=>{
    // The exact saved group was already authorized. The separate catalog
    // only enables its management controls; never substitute an empty list.
    if((cause instanceof ApiError&&[502,503,504].includes(cause.status))||
      (cause instanceof DOMException&&cause.name==='TimeoutError'))return null;
    throw cause;
  }):[];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Curriculum catalog" title="Exact subject group">
    <p><a href={subjectGroupPath(school.id,year.id)}>Back to this year’s subject groups</a></p>
    <section className="panel" aria-labelledby="exact-group">
      <h2 id="exact-group">{row.label}</h2>
      <p>{year.label} · {row.code} · {row.state==='ACTIVE'?'Active':'Retired'} · Revision {row.revision}</p>
      <h3>Saved subject order</h3>
      <ol>{row.subjects.map(subject=><li key={subject.id}>{subject.code} · {subject.label}</li>)}</ol>
      {row.state==='RETIRED'&&<p>This group is permanently retired. Its saved order remains visible and cannot be edited or reused in this year.</p>}
      <p>This list does not alter catalog subjects, classes, enrollment or teaching assignments.</p>
    </section>
    {catalog===null&&<section className="panel" aria-labelledby="subject-group-review-unavailable">
      <h2 id="subject-group-review-unavailable">Subject group management temporarily unavailable</h2>
      <p role="status">The subject catalog could not be checked. The saved subject order is shown above.</p>
      <a className="button secondary" href={subjectGroupPath(school.id,year.id,row.code)}>Reload this subject group</a>
    </section>}
    {canChange&&catalog!==null&&<>
      <section className="panel" aria-labelledby="subject-group-editor">
        <h2 id="subject-group-editor">Edit saved subject group</h2>
        <SubjectGroupEditor scope={scope} catalog={catalog} year={year} prior={row}/>
      </section>
      <section className="panel" aria-labelledby="subject-group-retire">
        <h2 id="subject-group-retire">Permanent retirement</h2>
        <SubjectGroupRetirement scope={scope} year={year} prior={row}/>
      </section>
    </>}
  </HomeworkFrame>;
}
