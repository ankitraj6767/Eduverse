import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {classLearningHref,LEARNING_MANAGE,LEARNING_READ} from '../../../../../../lib/learning-staff-contracts';
import {listStaffQuizzes} from '../../../../../../lib/staff-quiz-api';
import {STAFF_QUIZ_PAGE,staffQuizCourseScope,staffQuizFilter,staffQuizPath} from '../../../../../../lib/staff-quiz-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {exactQuizCourse} from './access';
import {QuizDraftForm} from './forms';

export const metadata:Metadata={title:'Course quiz authoring',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffCourseQuizzes({params,searchParams}:{
  params:Promise<{schoolId:string;courseId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const filter=staffQuizFilter.safeParse(await searchParams);
  if(!filter.success)notFound();
  const {year:yearId,class:classId,after}=filter.data;
  const scope=staffQuizCourseScope.safeParse({...await params,yearId,classId});
  if(!scope.success)notFound();
  const path=scope.data;
  const {school,token,context,audience}=await exactQuizCourse(path);
  const data=await academicView(listStaffQuizzes(token,path,after));
  const rows=data.slice(0,STAFF_QUIZ_PAGE),next=data.length>STAFF_QUIZ_PAGE&&rows.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Course quiz authoring" caption={audience}>
    <p className="lead">Write formative quizzes for {context.courseTitle}. These quizzes are separate from exams, marks, and report cards.</p>
    {(school.permissions.includes(LEARNING_MANAGE)||(context.courseState==='PUBLISHED'&&school.permissions.includes(LEARNING_READ)))&&
      <p><a href={classLearningHref(path,undefined,path.courseId)}>Back to course</a></p>}
    <div className={styles.layout+' '+styles.columns}>
      <section className={'panel '+styles.panel} aria-labelledby="staff-course-quiz-list">
        <h2 id="staff-course-quiz-list">Quizzes for this exact course</h2>
        {rows.length?<ul className={styles.items}>{rows.map(row=><li key={row.id} className={styles.item}>
          <h3><a href={staffQuizPath(path,row.id)}>{row.title}</a></h3>
          <p>{row.state==='DRAFT'?'Private draft':row.state==='PUBLISHED'?'Published · frozen':'Archived'}</p>
        </li>)}</ul>:<p>No quizzes on this page.</p>}
        {(after||next)&&<nav className="pagination" aria-label="Course quiz pages">
          {after&&<a href={staffQuizPath(path)}>First page</a>}
          {next&&<a href={staffQuizPath(path,undefined,next)}>Next page</a>}
        </nav>}
      </section>
      <section className={'panel '+styles.panel} aria-labelledby="staff-course-quiz-create">
        <h2 id="staff-course-quiz-create">Start a private draft</h2>
        <QuizDraftForm scope={path}/>
      </section>
    </div>
  </HomeworkFrame>;
}
