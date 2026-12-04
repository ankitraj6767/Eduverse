import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {learningId} from '../../../../../../../lib/learning-staff-contracts';
import {exactStaffQuiz} from '../../../../../../../lib/staff-quiz-api';
import {MAX_QUIZ_QUESTIONS,canAppendQuiz,canPublishQuiz,staffQuizCourseScope,staffQuizExactFilter,staffQuizPath,staffQuizPreviewPath}
  from '../../../../../../../lib/staff-quiz-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import styles from '../../../../homework/homework.module.css';
import {exactQuizCourse} from '../access';
import {QuizPublicationForm,QuizQuestionForm} from '../forms';

export const metadata:Metadata={title:'Private staff quiz paper',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactStaffQuizPage({params,searchParams}:{
  params:Promise<{schoolId:string;courseId:string;quizId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,courseId,quizId}=await params;
  const filter=staffQuizExactFilter.safeParse(await searchParams),id=learningId.safeParse(quizId);
  if(!filter.success||!id.success)notFound();
  const scope=staffQuizCourseScope.safeParse({schoolId,courseId,yearId:filter.data.year,classId:filter.data.class});
  if(!scope.success)notFound();
  const path=scope.data;
  const {school,token,context,audience}=await exactQuizCourse(path);
  const paper=await academicView(exactStaffQuiz(token,path,id.data));
  const {quiz,questions}=paper;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={quiz.title} caption={audience}>
    <p><a href={staffQuizPath(path)}>Back to course quizzes</a></p>
    <p className="lead">Private staff paper and answer key for {context.courseTitle}.</p>
    {quiz.state!=='ARCHIVED'&&<p><a className="button secondary" href={staffQuizPreviewPath(path,quiz.id)}>Preview questions without the answer key</a></p>}
    <section className={'panel '+styles.panel} aria-labelledby="exact-quiz-paper">
      <h2 id="exact-quiz-paper">Ordered questions and staff answer key</h2>
      <p><strong>Status:</strong> {quiz.state==='DRAFT'?'Private draft':quiz.state==='PUBLISHED'?'Published · paper frozen':'Archived'}</p>
      {quiz.state==='PUBLISHED'&&context.courseState==='DRAFT'&&
        <p>Learners cannot open this quiz while its course is a private draft.</p>}
      {questions.length?<ol className={styles.items}>{questions.map(question=><li className={styles.item} key={question.id}>
        <h3>{question.position}. {question.prompt}</h3>
        <ol type="A">{question.choices.map((choice,index)=><li key={index} className={styles.instructions}>
          {choice}{index===question.correctIndex&&<strong> · Correct answer</strong>}
        </li>)}</ol>
      </li>)}</ol>:<p>No questions yet. Add at least one question before publishing.</p>}
      {quiz.state==='DRAFT'&&questions.length>=MAX_QUIZ_QUESTIONS&&<p>This quiz has reached its 50-question limit.</p>}
    </section>
    {canAppendQuiz(paper)&&<section className={'panel '+styles.panel} aria-labelledby="append-exact-question">
      <h2 id="append-exact-question">Append a multiple-choice question</h2>
      <QuizQuestionForm scope={path} quiz={quiz.id} revision={quiz.revision}/>
    </section>}
    {canPublishQuiz(paper)&&<section className={'panel '+styles.panel} aria-labelledby="publish-exact-quiz">
      <h2 id="publish-exact-quiz">Review and publish</h2>
      <QuizPublicationForm key={quiz.revision+':'+context.courseState} scope={path} quiz={quiz.id} revision={quiz.revision}
        context={context} title={quiz.title} quantity={questions.length} audience={audience}/>
    </section>}
  </HomeworkFrame>;
}
