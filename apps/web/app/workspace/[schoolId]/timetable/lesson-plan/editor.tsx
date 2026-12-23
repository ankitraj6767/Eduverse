'use client';

import {useId,useRef,useState,useSyncExternalStore,useTransition} from 'react';
import {lessonPlanInput,type LessonPlanInput} from '../../../../../lib/dated-lesson-plan-contracts';
import {saveReviewedLessonPlan,type LessonSaveResult} from './actions';
import {LessonPlanText} from './text';
import styles from './lesson.module.css';

const subscribe=()=>()=>{};
const yes=()=>true;
const no=()=>false;

export function DatedLessonEditor({school,ticket,initial,date,schoolToday,timezone,revision,reloadPath,saveAction=saveReviewedLessonPlan}:{
  school:string;ticket:string;initial:LessonPlanInput;date:string;schoolToday:string;timezone:string;revision:number;reloadPath:string;saveAction?:typeof saveReviewedLessonPlan;
}){
  const id=useId(),ready=useSyncExternalStore(subscribe,yes,no);
  const [objective,setObjective]=useState(initial.objective);
  const [activities,setActivities]=useState(initial.activities);
  const [wrapUp,setWrapUp]=useState(initial.wrapUp??'');
  const [review,setReview]=useState<LessonPlanInput|null>(null);
  const [confirmed,setConfirmed]=useState(false);
  const [outcome,setOutcome]=useState<LessonSaveResult|null>(null);
  const [working,start]=useTransition();
  const sent=useRef(false);
  const locked=!!outcome&&outcome.kind!=='invalid';
  function prepare(){
    if(!ready||sent.current)return;
    const parsed=lessonPlanInput.safeParse({objective,activities,wrapUp:wrapUp.trim()?wrapUp:null});
    if(!parsed.success){
      const issue=parsed.error.issues[0];
      const field=issue.path[0]==='activities'?'Activity '+(typeof issue.path[1]==='number'?issue.path[1]+1:'list'):
        issue.path[0]==='wrapUp'?'Wrap-up':'Objective';
      setOutcome({kind:'invalid',message:field+': use 1–240 plain-text characters per item, no links, markup or line breaks.'});
      return;
    }
    setOutcome(null);setConfirmed(false);setReview(parsed.data);
  }
  function save(){
    if(!ready||!review||!confirmed||sent.current)return;
    sent.current=true;
    const exact=review;
    start(async()=>{
      let receipt:LessonSaveResult;
      try{receipt=await saveAction(school,ticket,exact,true);}
      catch{receipt={kind:'uncertain',message:'We couldn’t confirm this draft. Reload this exact plan before taking another action; nothing was retried.'};}
      setOutcome(receipt);setConfirmed(false);
      if(receipt.kind==='invalid'){sent.current=false;setReview(null);}
    });
  }
  function move(index:number,offset:number){
    const next=index+offset;
    if(next<0||next>=activities.length)return;
    setActivities((items)=>{const source=[...items];[source[index],source[next]]=[source[next],source[index]];return source;});
  }
  return <section className="panel" aria-labelledby={id+'-headline'}>
    <h2 id={id+'-headline'}>{revision?'Review a new draft revision':'Prepare a private draft'}</h2>
    <p>Plan activities only. Do not include names, contact details, grades, personal notes, links or attachments. One objective and one to eight activities, up to 240 characters per field.</p>
    {!review&&!locked&&<form aria-label="Write a private lesson draft" onSubmit={(event)=>{event.preventDefault();prepare();}}>
      <fieldset className={styles.fields} disabled={!ready||working}>
        <legend className="sr-only">Exact lesson draft text</legend>
        <label>Objective<input value={objective} onChange={(event)=>setObjective(event.target.value)} maxLength={480} required/></label>
        {activities.map((activity,index)=><div className={styles.activity} key={index}>
          <label>Activity {index+1}<input value={activity} onChange={(event)=>{
            const text=event.target.value;setActivities((items)=>items.map((value,i)=>i===index?text:value));
          }} maxLength={480} required/></label>
          <div className={styles.buttons}>
            {index>0&&<button type="button" className="button secondary" onClick={()=>move(index,-1)}>Move activity {index+1} up</button>}
            {index<activities.length-1&&<button type="button" className="button secondary" onClick={()=>move(index,1)}>Move activity {index+1} down</button>}
            {activities.length>1&&<button type="button" className="button secondary" onClick={()=>setActivities((items)=>items.filter((_,i)=>i!==index))}>Remove activity {index+1}</button>}
          </div>
        </div>)}
        {activities.length<8&&<button type="button" className="button secondary" onClick={()=>setActivities((items)=>[...items,''])}>Add activity</button>}
        <label>Wrap-up (optional)<input value={wrapUp} onChange={(event)=>setWrapUp(event.target.value)} maxLength={480}/></label>
        <button type="submit" className="button">Review exact draft</button>
      </fieldset>
    </form>}
    {review&&!locked&&<form aria-label="Confirm exact lesson draft" onSubmit={(event)=>{event.preventDefault();save();}}>
      <p>Lesson date: {date}. Reviewed school date: {schoolToday} ({timezone}). {revision ? "New immutable version after revision "+revision+"." : "First immutable draft."}</p>
      <LessonPlanText text={review}/>
      <fieldset className={styles.confirm} disabled={!ready||working}>
        <legend className="sr-only">Confirm private lesson draft</legend>
        <label><input type="checkbox" checked={confirmed} onChange={(event)=>setConfirmed(event.target.checked)}/> Confirm this exact draft</label>
        <button type="submit" className="button" disabled={!confirmed}>Save reviewed draft</button>
        <button type="button" className="button secondary" onClick={()=>{if(sent.current)return;setConfirmed(false);setReview(null);}}>Back to editing</button>
      </fieldset>
    </form>}
    {outcome&&<p role={outcome.kind==='saved'?'status':'alert'} className={outcome.kind==='saved'?'success':'alert'}>{outcome.message}</p>}
    {locked&&<a className="button secondary" href={reloadPath}>Reload exact plan</a>}
    {working&&<p role="status">Working…</p>}
  </section>;
}

