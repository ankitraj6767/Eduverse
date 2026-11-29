'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import type {z} from 'zod';
import {MAX_QUIZ_CHOICES,MIN_QUIZ_CHOICES,newStaffQuizQuestion,staffQuizPath,type quizCourseContext,type StaffQuizCourseScope}
  from '../../../../../../lib/staff-quiz-contracts';
import styles from '../../../homework/homework.module.css';
import {appendQuizQuestion,createQuizDraft,publishReviewedQuiz,type QuizSave} from './actions';

const idle:QuizSave={kind:'idle'};
const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
const useReady=()=>useSyncExternalStore(subscribe,clientReady,serverReady);
function Result({state,url}:{state:QuizSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='saved'?'status':'alert'}>{state.message}</p>}
    {state.kind==='stale'&&<p><a href={url}>Reload exact quiz workspace</a></p>}
  </>;
}
export function QuizDraftForm({scope}:{scope:StaffQuizCourseScope}){
  const [state,submit,busy]=useActionState<QuizSave,FormData>((_state,data)=>createQuizDraft(scope,data),idle);
  return <form className={styles.form} action={submit} aria-label="Create private quiz draft">
    <fieldset className={styles.form} disabled={busy||state.kind==='saved'||state.kind==='stale'}>
      <label>Quiz title<input name="title" type="text" maxLength={140} required autoComplete="off"/></label>
      <button className="button primary" type="submit">{busy?'Saving draft…':'Create private draft'}</button>
    </fieldset>
    <Result state={state} url={staffQuizPath(scope)}/>
    {state.quiz&&<a href={staffQuizPath(scope,state.quiz)}>Open the created quiz draft</a>}
  </form>;
}
export function QuizQuestionForm({scope,quiz,revision}:{scope:StaffQuizCourseScope;quiz:string;revision:number}){
  const ready=useReady();
  const [prompt,setPrompt]=useState('');
  const [values,setValues]=useState(['','']);
  const [correct,setCorrect]=useState('');
  const [state,submit,busy]=useActionState<QuizSave,FormData>(async(_state,data)=>{
    const result=await appendQuizQuestion(scope,quiz,data);
    if(result.kind==='saved'){setPrompt('');setValues(['','']);setCorrect('');}
    return result;
  },idle);
  const valid=newStaffQuizQuestion.safeParse({prompt,choices:values,correctIndex:correct,expectedRevision:String(revision)}).success;
  return <form className={styles.form} action={submit} aria-label="Append ordered quiz question">
    <fieldset className={styles.form} disabled={!ready||busy||state.kind==='stale'}>
      <input name="expectedRevision" type="hidden" value={revision}/>
      <label>Question prompt<input name="prompt" maxLength={1000} required value={prompt} onChange={event=>setPrompt(event.target.value)}/></label>
      <fieldset className={styles.form}>
        <legend>Ordered choices and correct answer</legend>
        <p>Enter 2–6 distinct choices. Select the one correct answer. The answer key stays in this staff workspace.</p>
        {values.map((text,i)=><div key={i} className={styles.item}>
          <label>Choice {i+1}<input name="choice" maxLength={280} required value={text} onChange={event=>{
            const value=event.target.value;
            setValues(previous=>previous.map((entry,index)=>index===i?value:entry));
            if(correct===String(i))setCorrect('');
          }}/></label>
          <label className="role-checkbox"><input type="radio" name="correctIndex" value={i} required checked={correct===String(i)}
            onChange={()=>setCorrect(String(i))}/> Choice {i+1} is correct</label>
        </div>)}
        <div className={styles.inlineActions}>
          <button className="button secondary" type="button" disabled={values.length>=MAX_QUIZ_CHOICES}
            onClick={()=>setValues(previous=>[...previous,''])}>Add another choice</button>
          <button className="button secondary" type="button" disabled={values.length<=MIN_QUIZ_CHOICES} onClick={()=>{
            if(correct===String(values.length-1))setCorrect('');
            setValues(previous=>previous.slice(0,-1));
          }}>Remove last choice</button>
        </div>
      </fieldset>
      {values.every(value=>value.trim())&&new Set(values.map(value=>value.trim().toLowerCase())).size!==values.length&&
        <p role="status">Choices must be distinct, ignoring case and surrounding spaces.</p>}
      <button className="button primary" type="submit" disabled={!valid}>{busy?'Saving question…':'Append question'}</button>
    </fieldset>
    <Result state={state} url={staffQuizPath(scope,quiz)}/>
  </form>;
}
export function QuizPublicationForm({scope,quiz,revision,context,title,quantity,audience}:{
  scope:StaffQuizCourseScope;quiz:string;revision:number;context:z.output<typeof quizCourseContext>;title:string;quantity:number;audience:string;
}){
  const ready=useReady();
  const [confirmed,setConfirmed]=useState(false);
  const [state,submit,busy]=useActionState<QuizSave,FormData>((_state,data)=>publishReviewedQuiz(scope,quiz,context,data),idle);
  return <form className={styles.form} action={submit} aria-label="Review and publish exact quiz">
    <p><strong>Quiz:</strong> {title} · {quantity} {quantity===1?'question':'questions'} · Draft revision {revision}</p>
    <p><strong>Course:</strong> {context.courseTitle} · {audience}</p>
    <p>Publishing permanently freezes the order, wording, choices and answer key. Learners see only the published questions; linked guardians can see only their learner’s submitted score.</p>
    {context.courseState==='DRAFT'&&<p>The course is still a private draft. The frozen quiz becomes available to eligible learners only once the course is published.</p>}
    <fieldset className={styles.form} disabled={!ready||busy||state.kind==='stale'||state.kind==='saved'}>
      <input name="expectedRevision" type="hidden" value={revision}/>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" checked={confirmed} required
        onChange={event=>setConfirmed(event.target.checked)}/> I reviewed this exact paper, answer key, and class. Publish it.</label>
      <button className="button primary" type="submit" disabled={!confirmed}>{busy?'Checking quiz…':'Publish and freeze quiz'}</button>
    </fieldset>
    <Result state={state} url={staffQuizPath(scope,quiz)}/>
  </form>;
}
