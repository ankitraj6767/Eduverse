import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../../lib/academic-view';
import {learningId} from '../../../../../../../../lib/learning-staff-contracts';
import {exactStaffQuizPreview} from '../../../../../../../../lib/staff-quiz-api';
import {staffQuizCourseScope,staffQuizExactFilter,staffQuizPath,staffQuizPreviewPath} from '../../../../../../../../lib/staff-quiz-contracts';
import {HomeworkFrame} from '../../../../../homework/frame';
import styles from '../../../../../homework/homework.module.css';
import {exactQuizCourse} from '../../access';

export const metadata:Metadata={title:'Private staff quiz question preview',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function StaffQuizPreview({params,searchParams}:{
  params:Promise<{schoolId:string;courseId:string;quizId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,courseId,quizId}=await params;
  const filter=staffQuizExactFilter.safeParse(await searchParams),id=learningId.safeParse(quizId);
  if(!filter.success||!id.success)notFound();
  const scope=staffQuizCourseScope.safeParse({schoolId,courseId,yearId:filter.data.year,classId:filter.data.class});
  if(!scope.success)notFound();
  const {school,token,audience}=await exactQuizCourse(scope.data);
  const paper=await academicView(exactStaffQuizPreview(token,scope.data,id.data));
  if(!paper)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Quiz question preview" caption="Private staff workspace">
    <p role="status">The complete quiz questions could not be verified.</p>
    <p><a href={staffQuizPreviewPath(scope.data,id.data)}>Try this exact preview again</a></p>
    <p><a href={staffQuizPath(scope.data,id.data)}>Back to this staff quiz paper</a></p>
  </HomeworkFrame>;
  const {quiz,questions:prompts}=paper;
  if(quiz.state==='ARCHIVED')notFound();
  // Server-rendered controls; no submit path or key is available on this preview.
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={quiz.title} caption={audience}>
    <p><a href={staffQuizPath(scope.data,quiz.id)}>Back to this staff quiz paper</a></p>
    <section className={'panel '+styles.panel} aria-labelledby="staff-quiz-preview">
      <h2 id="staff-quiz-preview">Preview questions</h2>
      <p>This preview is for staff. You can try selecting choices, but nothing is submitted or scored.</p>
      {prompts.length?<ol className={styles.items}>{prompts.map(question=>
        <li key={question.position} className={styles.item}>
          <fieldset>
            <legend>{question.position}. {question.prompt}</legend>
            {question.choices.map((choice,index)=><p key={index}>
              <label><input type="radio" name={'preview-question-'+question.position}/> {choice}</label>
            </p>)}
          </fieldset>
        </li>)}</ol>:<p>There are no questions to preview yet.</p>}
    </section>
  </HomeworkFrame>;
}
