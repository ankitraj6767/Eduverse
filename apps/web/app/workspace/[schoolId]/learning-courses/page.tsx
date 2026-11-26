import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {staffLearningCourses,staffLearningOptions} from '../../../../lib/learning-staff-api';
import {classLearningBase,classLearningHref,LEARNING_PAGE,learningPickerQuery,type LearningScope} from '../../../../lib/learning-staff-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {exactLearningAudience,learningClassChoices,staffLearningAccess} from './access';
import {CourseDraftForm} from './forms';

export const metadata:Metadata={title:'Class learning courses',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function StaffLearningPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=learningPickerQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {year,class:cls,after}=query.data;
  const access=await staffLearningAccess((await params).schoolId);
  const {school,token}=access;
  const base=classLearningBase(school.id);
  const scope:LearningScope|null=year&&cls?{schoolId:school.id,yearId:year,classId:cls}:null;
  const picker=scope?null:await learningClassChoices(access,year);
  const options=scope?await academicView(staffLearningOptions(token,scope)):null;
  const mayManage=access.mayManage&&!!options?.canManage;
  const records=scope?await academicView(staffLearningCourses(token,scope,after)):[];
  const slice=records.slice(0,LEARNING_PAGE);
  const rows=mayManage?slice:slice.filter((item)=>item.state==='PUBLISHED');
  const more=records.length>LEARNING_PAGE&&slice.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Class learning courses"
    caption={options?exactLearningAudience(options):'Staff learning'}>
    <p className="lead">Write and review ordered plain-text lessons for an exact class. Publishing freezes lessons and opens the course to eligible learners and families. No notifications, quizzes, or media uploads.</p>
    {scope&&<p><Link className="button secondary" href={base} prefetch={false}>Choose another class</Link></p>}
    {picker?.wide&&!year&&<section className={'panel '+styles.panel}>
      <h2>Select an academic year</h2>
      {picker.years.length?<ul className="academic-list">{picker.years.map((item)=><li key={item.id}>
        <strong>{item.label}</strong><Link prefetch={false} className="button secondary"
          href={base+'?'+new URLSearchParams({year:item.id})} aria-label={'Select year '+item.label}>Select year</Link>
      </li>)}</ul>:<p>No academic years are available.</p>}
    </section>}
    {picker&&(!picker.wide||year)&&<section className={'panel '+styles.panel}>
      <h2>{picker.wide?'Select a class':'Select an assigned class'}</h2>
      {picker.choices.length?<ul className="academic-list">{picker.choices.map((item)=><li key={item.yearId+':'+item.classId}>
        <div><strong>{item.label} · Section {item.section}</strong><p className="hint">{item.yearLabel}</p></div>
        <Link prefetch={false} className="button secondary"
          href={classLearningHref({schoolId:school.id,yearId:item.yearId,classId:item.classId})}
          aria-label={'Open courses for '+item.label+' section '+item.section+', '+item.yearLabel}>Open class</Link>
      </li>)}</ul>:<p>No eligible classes are available. Staff without academic catalogue access can select assigned classes only.</p>}
      {year&&<p><Link href={base} prefetch={false}>Choose another year</Link></p>}
    </section>}
    {scope&&options&&<div className={styles.layout+(mayManage?' '+styles.columns:'')}>
      <section className={'panel '+styles.panel} aria-labelledby="class-courses">
        <h2 id="class-courses">Courses for this class</h2>
        {!mayManage&&<p className="hint">You may view published courses only.</p>}
        {rows.length?<ul className={styles.items}>{rows.map((item)=><li key={item.id} className={styles.item}>
          <h3><Link prefetch={false} className="text-link" href={classLearningHref(scope,undefined,item.id)}>{item.title}</Link></h3>
          <p>{item.subjectLabel} · {item.state==='DRAFT'?'Private draft':item.state==='PUBLISHED'?'Published':'Archived'}</p>
          <p className={styles.instructions}>{item.summary}</p>
        </li>)}</ul>:<p>No courses are visible on this page.</p>}
        {(after||more)&&<nav className="pagination" aria-label="Course pages">
          {after&&<Link prefetch={false} href={classLearningHref(scope)}>First page</Link>}
          {more&&<Link prefetch={false} href={classLearningHref(scope,more)}>Next page</Link>}
        </nav>}
      </section>
      {mayManage&&<section className={'panel '+styles.panel} aria-labelledby="new-course">
        <h2 id="new-course">Create a private draft</h2>
        {options.subjects.length?<CourseDraftForm scope={scope} subjects={options.subjects}/>:<p>No subjects are available in this academic year.</p>}
      </section>}
    </div>}
  </HomeworkFrame>;
}
