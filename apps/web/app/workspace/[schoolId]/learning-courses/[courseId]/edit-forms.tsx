'use client';

import {useActionState,useState} from 'react';
import {classLearningHref,type LearningScope} from '../../../../../lib/learning-staff-contracts';
import styles from '../../homework/homework.module.css';
import type {CourseSave} from '../actions';
import {editCourseDraft,editCourseLesson} from './edit-actions';

type CourseEdit={kind:'course';title:string;text:string};
type LessonEdit={kind:'lesson';title:string;text:string;id:string;position:number};
type Fields={title:string;text:string};
type LocalDraft=Fields&{revision:number};
export function DraftEditForm({scope,course,revision,item}:{scope:LearningScope;course:string;revision:number;item:CourseEdit|LessonEdit}){
  const [expanded,setExpanded]=useState(false);
  const [local,setLocal]=useState<LocalDraft|null>(null);
  const [ignoredResult,setIgnoredResult]=useState<CourseSave>();
  const [state,send,busy]=useActionState<CourseSave,FormData>(async(previous,form)=>{
    if(previous.kind==='stale')return previous;
    try {
      const result=item.kind==='course'?await editCourseDraft(scope,course,form):await editCourseLesson(scope,course,item.id,form);
      if(result.kind==='success')setLocal(null);
      return result;
    } catch (error:unknown) {
      // Browser fetch failures reject with TypeError. Leave Next route
      // control flow and other action failures to the existing boundary.
      if(!(error instanceof TypeError))throw error;
      return {kind:'stale',message:'The edit could not be confirmed. Copy your unsaved text, then reload the latest draft before trying again.'};
    }
  },{kind:'idle'});
  const display=local??item;
  const isCourse=item.kind==='course';
  const target=isCourse?'course details':'lesson '+item.position;
  const superseded=local!==null&&local.revision!==revision;
  const result=ignoredResult===state?null:state;
  const locked=busy||superseded||result?.kind==='stale';
  const changed=!!local&&(local.title!==item.title||local.text!==item.text);
  const update=(change:Partial<Fields>)=>{
    if(result?.kind==='error'||result?.kind==='success')setIgnoredResult(state);
    setLocal((current)=>({...current??{title:item.title,text:item.text,revision},...change}));
  };
  return <details className="attendance-roster" onToggle={(event)=>setExpanded(event.currentTarget.open)}>
    <summary>Edit {target}</summary>
    {expanded&&<form className={styles.form} action={send} onReset={(event)=>event.preventDefault()} aria-label={'Edit '+target}>
      <p className="hint">{isCourse?'The assigned subject and class cannot be changed here.':'This changes only the text. The lesson keeps its place in the course.'}</p>
      <input type="hidden" name="expectedRevision" value={local?.revision??revision}/>
      <label>{isCourse?'Draft title':'Saved lesson title'}<input name="title" maxLength={140} value={display.title}
        required readOnly={locked} onChange={(event)=>update({title:event.target.value})}/></label>
      <label>{isCourse?'Draft summary':'Saved lesson text'}<textarea name={isCourse?'summary':'body'}
        maxLength={isCourse?1200:18000} value={display.text} required readOnly={locked}
        onChange={(event)=>update({text:event.target.value})}/></label>
      <div><button type="submit" className="button secondary" disabled={!changed||locked}>{busy?'Saving…':'Save '+target}</button></div>
      {superseded&&result?.kind!=='stale'&&<p role="alert">The current draft changed while you were editing. Save is unavailable. Copy your unsaved text before reloading.</p>}
      {result?.message&&<p role={result.kind==='success'?'status':'alert'}>{result.message}</p>}
      {(superseded||result?.kind==='stale')&&<p><a href={classLearningHref(scope,undefined,course)}>Reload current draft (discards unsaved edits)</a></p>}
    </form>}
  </details>;
}
