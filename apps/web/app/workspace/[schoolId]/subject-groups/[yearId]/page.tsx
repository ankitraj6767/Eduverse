import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {getSubjectGroupCatalog,getSubjectGroups} from '../../../../../lib/subject-group-api';
import {SUBJECT_GROUP_PAGE,subjectGroupCode,subjectGroupPath,subjectGroupYearScope,type SubjectGroupYearScope} from '../../../../../lib/subject-group-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {subjectGroupYearAccess} from '../access';
import {SubjectGroupEditor} from '../forms';

export const metadata:Metadata={title:'Academic year subject groups',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactYearSubjectGroups({params,searchParams}:{
  params:Promise<SubjectGroupYearScope>;searchParams:Promise<{after?:string|string[]}>}){
  const scope=subjectGroupYearScope.safeParse(await params),after=subjectGroupCode.optional().safeParse((await searchParams).after);
  if(!scope.success||!after.success)notFound();
  const {school,token,year,manage}=await subjectGroupYearAccess(scope.data.schoolId,scope.data.yearId);
  const rows=await academicView(getSubjectGroups(token,scope.data,after.data));
  const catalog=manage?await academicView(getSubjectGroupCatalog(token,scope.data)):[];
  const visible=rows.slice(0,SUBJECT_GROUP_PAGE),last=visible.at(-1),base=subjectGroupPath(school.id,year.id);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Curriculum catalog" title="Academic year subject groups">
    <nav className="workspace-tools" aria-label="Subject group navigation">
      <a className="button secondary" href={'/workspace/'+school.id+'/curriculum?'+new URLSearchParams({year:year.id})}>Back to this year’s curriculum</a>
      <a className="button secondary" href={subjectGroupPath(school.id)}>Choose another academic year</a>
    </nav>
    <p>{year.label} · {year.startsOn} to {year.endsOn}</p>
    <p className="lead">These groups are ordered private catalog lists for this year only. They do not indicate that teaching took place or that anyone is assigned.</p>
    <section className="panel" aria-labelledby="current-subject-groups">
      <h2 id="current-subject-groups">Groups for {year.label}</h2>
      {visible.length?<ul className={styles.items}>{visible.map(row=><li className={styles.item} key={row.code}>
        <a href={subjectGroupPath(school.id,year.id,row.code)}>{row.label}</a>
        <p>{row.code} · {row.state==='ACTIVE'?'Active':'Retired'} · Revision {row.revision}</p>
      </li>)}</ul>:<p>No groups appear on this page.</p>}
      {(after.data||(last&&rows.length>SUBJECT_GROUP_PAGE))&&<nav className="pagination" aria-label="Subject group pages">
        {after.data&&<a href={base}>First page</a>}
        {last&&rows.length>SUBJECT_GROUP_PAGE&&<a href={base+'?'+new URLSearchParams({after:last.code})}>Next page</a>}
      </nav>}
    </section>
    {manage&&<section className="panel" aria-labelledby="new-subject-group">
      <h2 id="new-subject-group">Create a subject group</h2>
      <p><a className="button secondary" href={base+'/reviewed-new'}>Review an unused group code with the school</a></p>
      {catalog.length?<SubjectGroupEditor scope={scope.data} year={year} catalog={catalog} prior={null}/>:
        <p>Add a catalog subject to this year before configuring a group.</p>}
    </section>}
  </HomeworkFrame>;
}
