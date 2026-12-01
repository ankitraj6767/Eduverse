import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import { staffQuizCourseContext } from '../../../../../lib/staff-quiz-api';
import { QUIZZES_MANAGE, staffQuizPath } from '../../../../../lib/staff-quiz-contracts';
import {staffLearningDetail} from '../../../../../lib/learning-staff-api';
import {allowedLearningTransition,classLearningHref,learningDetailQuery,learningId,MAX_LESSONS,type LearningScope} from '../../../../../lib/learning-staff-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {exactLearningAudience,scopedLearningAccess} from '../access';
import {CourseLessonForm,CoursePublicationForm} from '../forms';
import {DraftEditForm} from './edit-forms';

export const metadata:Metadata={title:'Exact class course',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffCourse({params,searchParams}: {
  params:Promise<{schoolId:string;courseId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const route=await params;
  const id=learningId.safeParse(route.courseId),schoolId=learningId.safeParse(route.schoolId);
  const {fromAfter,...selection}=await searchParams;
  const query=learningDetailQuery.safeParse(selection);
  if(!id.success||!query.success||!schoolId.success)notFound();
  const scope:LearningScope={schoolId:schoolId.data,yearId:query.data.year,classId:query.data.class};
  const {school,token,options,canManage}=await scopedLearningAccess(scope);
  const detail=await academicView(staffLearningDetail(token,scope,id.data));
  const {course,lessons}=detail;
  if(!canManage&&course.state!=='PUBLISHED')notFound();
  // A list cursor is navigation only. The exact course and permissions
  // are verified independently, and its authorized list sorts by UUID.
  const origin=learningId.safeParse(fromAfter);
  const backAfter=origin.success&&origin.data===fromAfter&&origin.data<course.id?origin.data:undefined;
  const quizScope={...scope,courseId:course.id};
  const quizAccess=course.state!=='ARCHIVED'&&school.permissions.includes(QUIZZES_MANAGE)
    ? await staffQuizCourseContext(token,quizScope).then(()=>'confirmed' as const).catch((error:unknown)=>
        (error instanceof ApiError&&[502,503,504].includes(error.status))||
        (error instanceof DOMException&&error.name==='TimeoutError')?'unavailable' as const:'unconfirmed' as const)
    : 'unconfirmed';
  const audience=exactLearningAudience(options);
  const target=allowedLearningTransition(detail);
  const mayEdit=canManage&&course.state==='DRAFT';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={course.title} caption={audience}>
    <Link href={classLearningHref(scope,backAfter)} prefetch={false} className="text-link">Back to class courses</Link>
    {quizAccess==='confirmed'&&<p><a className="button secondary" href={staffQuizPath(quizScope)}>Author course quizzes</a></p>}
    {quizAccess==='unavailable'&&<section className={'panel '+styles.panel} aria-label="Course quiz access">
      <p role="status">Could not check quiz-authoring access for this course.</p>
      <p><a href={classLearningHref(scope,backAfter,course.id)}>Check quiz access again</a></p>
    </section>}
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="course-review">
      <h2 id="course-review">Exact course content</h2>
      <p><strong>Status:</strong> {course.state==='DRAFT'?'Private draft':course.state==='PUBLISHED'?'Published · lessons frozen':'Archived permanently'}</p>
      <p><strong>Class:</strong> {audience}</p>
      <p><strong>Subject:</strong> {course.subjectLabel}</p>
      <p className={styles.instructions}>{course.summary}</p>
      {mayEdit&&<DraftEditForm scope={scope} course={course.id} revision={course.revision}
        item={{kind:'course',title:course.title,text:course.summary}}/>}
      <h3>Ordered lessons</h3>
      {lessons.length?<ol className={styles.items}>{lessons.map((lesson)=><li key={lesson.id} className={styles.item}>
        <h4>{lesson.position}. {lesson.title}</h4><p className={styles.instructions}>{lesson.body}</p>
        {mayEdit&&<DraftEditForm scope={scope} course={course.id} revision={course.revision}
          item={{kind:'lesson',id:lesson.id,position:lesson.position,title:lesson.title,text:lesson.body}}/>}
      </li>)}</ol>:<p>No lessons yet. Add a lesson before publishing.</p>}
    </section>
    {mayEdit&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="append-lesson">
      <h2 id="append-lesson">Append a plain-text lesson</h2>
      {lessons.length>=MAX_LESSONS?<p>This draft has reached its 200-lesson limit.</p>:<CourseLessonForm scope={scope} course={course.id} revision={course.revision}/>}
    </section>}
    {canManage&&target&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="course-publish">
      <h2 id="course-publish">{target==='PUBLISHED'?'Review and publish':'Review and archive'}</h2>
      <CoursePublicationForm key={target+':'+course.revision} scope={scope} course={course.id} revision={course.revision} target={target} audience={audience} lessons={lessons.length}/>
    </section>}
  </HomeworkFrame>;
}
