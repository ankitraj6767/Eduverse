'use client';
import Link from 'next/link';
import {useActionState,useRef,useState} from 'react';
import {classLearningHref,type LearningOptions,type LearningScope} from '../../../../lib/learning-staff-contracts';
import styles from '../homework/homework.module.css';
import {appendCourseLesson,changeCoursePublication,draftLearningCourse,type CourseSave} from './actions';

const initial:CourseSave={kind:'idle'};
function Feedback({state,url}:{state:CourseSave;url:string}){
  return <>
    {state.message&&<p role={state.kind==='success'?'status':'alert'}>{state.message}</p>}
    {state.kind==='stale'&&<p><a href={url} className="button secondary">Reload current course</a></p>}
  </>;
}
export function CourseDraftForm({scope,subjects}:{scope:LearningScope;subjects:LearningOptions['subjects']}){
  const [state,send,busy]=useActionState<CourseSave,FormData>(async(_old,form)=>draftLearningCourse(scope,form),initial);
  return <form action={send} onReset={(event)=>event.preventDefault()} className={styles.form} aria-label="Create course draft">
    <fieldset disabled={busy||state.kind==='stale'||state.kind==='success'} className={styles.form}>
      <label>Course subject<select name="subject" required defaultValue="">
        <option value="">Choose a subject</option>{subjects.map((row)=><option key={row.id} value={row.id}>{row.label} ({row.code})</option>)}
      </select></label>
      <label>Course title<input name="title" required maxLength={140}/></label>
      <label>Plain-text summary<textarea name="summary" required maxLength={1200}/></label>
      <div><button type="submit" className="button primary">{busy?'Saving draft…':'Save private course draft'}</button></div>
    </fieldset>
    <Feedback state={state} url={classLearningHref(scope)}/>
    {state.course&&<p><Link prefetch={false} href={classLearningHref(scope,undefined,state.course)}>Open created course draft</Link></p>}
  </form>;
}
export function CourseLessonForm({scope,course,revision}:{scope:LearningScope;course:string;revision:number}){
  const title=useRef<HTMLInputElement>(null);
  const body=useRef<HTMLTextAreaElement>(null);
  const [state,send,busy]=useActionState<CourseSave,FormData>(async(_old,form)=>{
    const changed=await appendCourseLesson(scope,course,form);
    if(changed.kind==='success'){
      if(title.current)title.current.value='';
      if(body.current)body.current.value='';
    }
    return changed;
  },initial);
  return <form action={send} onReset={(event)=>event.preventDefault()} className={styles.form} aria-label="Add a plain-text lesson">
    <fieldset disabled={busy||state.kind==='stale'} className={styles.form}>
      <input type="hidden" name="expectedRevision" value={revision}/>
      <label>Lesson title<input ref={title} name="title" maxLength={140} required/></label>
      <label>Lesson text<textarea ref={body} name="body" maxLength={18000} required/></label>
      <div><button type="submit" className="button primary">{busy?'Saving lesson…':'Append lesson'}</button></div>
    </fieldset>
    <Feedback state={state} url={classLearningHref(scope,undefined,course)}/>
  </form>;
}
export function CoursePublicationForm({scope,course,revision,target,audience,lessons}:{scope:LearningScope;course:string;
  revision:number;target:'PUBLISHED'|'ARCHIVED';audience:string;lessons:number}){
  const [confirmed,setConfirmed]=useState(false);
  const [state,send,busy]=useActionState<CourseSave,FormData>(async(_old,form)=>changeCoursePublication(scope,course,form),initial);
  const publishing=target==='PUBLISHED';
  return <form action={send} className={styles.form} aria-label={publishing?'Review course publication':'Review course archival'}>
    <p>{publishing?'Publishing freezes the ordered lessons and opens them to eligible linked learners and families.':
      'Archiving permanently removes the published course from the learner and family view. The staff record stays.'}</p>
    <p><strong>Audience:</strong> {audience} · {lessons} {lessons===1?'lesson':'lessons'}</p>
    <fieldset disabled={busy||state.kind==='stale'||state.kind==='success'} className={styles.form}>
      <input type="hidden" name="expectedRevision" value={revision}/>
      <input type="hidden" name="state" value={target}/>
      <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={confirmed}
        onChange={(event)=>setConfirmed(event.target.checked)}/> {publishing?'I reviewed this exact course, lesson order, and class. Publish it.':
        'I reviewed this exact course and class. Archive it permanently.'}</label>
      <div><button type="submit" disabled={!confirmed} className="button secondary">{busy?'Applying change…':publishing?'Publish course':'Archive course permanently'}</button></div>
    </fieldset>
    <Feedback state={state} url={classLearningHref(scope,undefined,course)}/>
  </form>;
}
