'use client';
import {createContext,useActionState,useContext,useRef,useState,useSyncExternalStore,type ReactNode} from 'react';
import {sameSurveyContent,staffSurveyAuthorPath,staffSurveyDraft,staffSurveyHome,staffSurveyStateLabel,surveyChangeTarget,
  type SurveyDefinition,type SurveyDraft,type SurveyScope} from '../../../../lib/staff-survey-admin-contracts';
import styles from '../homework/homework.module.css';
import {changeReviewedSurveyState,saveSurveyDraft,type SurveySave} from './actions';
import {SurveyQuestions} from './review';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
type InputQuestion={key:number;prompt:string;choices:string[]};
function note(result:SurveySave){
  return result.message&&<p role={result.kind==='saved'?'status':'alert'}>{result.message}</p>;
}
const isSettled=(result:SurveySave)=>['saved','stale','uncertain'].includes(result.kind);

type ReviewPhase='ready'|'pending'|'settled';
type ExactDraftReview={phase:ReviewPhase;run:(prior:SurveySave,action:()=>Promise<SurveySave>)=>Promise<SurveySave>};
const ExactDraftReviewContext=createContext<ExactDraftReview|null>(null);

export function SurveyExactDraftReview({children}:{children:ReactNode}){
  const current=useRef<ReviewPhase>('ready');
  const [phase,setPhase]=useState<ReviewPhase>('ready');
  const update=(next:ReviewPhase)=>{current.current=next;setPhase(next);};
  const run:ExactDraftReview['run']=async(prior,action)=>{
    if(current.current!=='ready'||isSettled(prior))return prior;
    // This ref is shared by both forms and changes before React repaints.
    update('pending');
    let result:SurveySave;
    try{result=await action();}
    catch{result={kind:'uncertain',message:'The change was not confirmed. Reload this exact survey before another attempt. No retry was made.'};}
    update(isSettled(result)?'settled':'ready');
    return result;
  };
  return <ExactDraftReviewContext.Provider value={{phase,run}}>
    {phase==='pending'&&<p role="status">Checking this reviewed survey change. Other actions on this draft are paused.</p>}
    {phase==='settled'&&<p className="hint">The definition below is the earlier reviewed revision. Reload this survey before making another change.</p>}
    {children}
  </ExactDraftReviewContext.Provider>;
}

export function SurveyDraftForm({school,definition,guidance}:{school:string;definition:SurveyDefinition|null;guidance:string}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [title,setTitle]=useState(definition?.title??'');
  const [questions,setQuestions]=useState<InputQuestion[]>(()=>definition?definition.questions.map((q,i)=>({...q,key:i})):
    [{key:0,prompt:'',choices:['','']}]);
  const counter=useRef(questions.length);
  const [checked,setChecked]=useState(false);
  const [preview,setPreview]=useState<SurveyDraft|null>(null);
  const review=useContext(ExactDraftReviewContext);
  const [result,submit,busy]=useActionState<SurveySave,FormData>(async(prior,form)=>{
    const save=()=>saveSurveyDraft(school,definition,preview,form);
    const saved=await (review?review.run(prior,save):save());setChecked(false);return saved;
  },{kind:'idle'});
  const parsed=staffSurveyDraft.safeParse({title,questions:questions.map(({prompt,choices})=>({prompt,choices}))});
  const canPreview=parsed.success&&(!definition||!sameSurveyContent(definition,parsed.data));
  const settled=isSettled(result);
  function adjust(key:number,change:(question:InputQuestion)=>InputQuestion){
    setQuestions(rows=>rows.map(row=>row.key===key?change(row):row));
  }
  return <>
    <p>{guidance}</p>
    {!preview&&<fieldset className={styles.form} disabled={!ready||busy||settled||(review!==null&&review.phase!=='ready')}>
      <legend>Draft survey definition</legend>
      <label>Survey title<input maxLength={120} required value={title} onChange={e=>setTitle(e.target.value)}/></label>
      {questions.map((question,index)=><fieldset className={styles.form} key={question.key}>
        <legend>Question {index+1}</legend>
        <label>Question {index+1} prompt<input maxLength={200} required value={question.prompt}
          onChange={e=>adjust(question.key,q=>({...q,prompt:e.target.value}))}/></label>
        {question.choices.map((choice,position)=><div key={position} className={styles.form}>
          <label>Question {index+1} choice {position+1}<input maxLength={80} required value={choice}
            onChange={e=>adjust(question.key,q=>({...q,choices:q.choices.map((c,i)=>i===position?e.target.value:c)}))}/></label>
          {question.choices.length>2&&<button type="button" className="button secondary"
            onClick={()=>adjust(question.key,q=>({...q,choices:q.choices.filter((_,i)=>i!==position)}))}>Remove choice {position+1} from question {index+1}</button>}
        </div>)}
        {question.choices.length<5&&<button className="button secondary" type="button"
          onClick={()=>adjust(question.key,q=>({...q,choices:[...q.choices,'']}))}>Add choice to question {index+1}</button>}
        {questions.length>1&&<button className="button secondary" type="button" onClick={()=>setQuestions(rows=>rows.filter(q=>q.key!==question.key))}>Remove question {index+1}</button>}
      </fieldset>)}
      {questions.length<8&&<button className="button secondary" type="button" onClick={()=>{
        const key=counter.current++;setQuestions(rows=>[...rows,{key,prompt:'',choices:['','']}]);
      }}>Add question</button>}
      <p className="hint">Enter 1 to 8 questions, each with 2 to 5 different choices. Staff can choose one option per question.</p>
      <button className="button primary" type="button" disabled={!canPreview}
        onClick={()=>{if(parsed.success){setChecked(false);setPreview(parsed.data);}}}>Review draft</button>
    </fieldset>}
    {preview&&<form className={styles.form} action={submit} aria-label="Save reviewed survey draft">
      <fieldset className={styles.form} disabled={!ready||busy||settled||(review!==null&&review.phase!=='ready')}>
        <legend>Review the exact draft{definition?' update':''}</legend>
        <h3>{preview.title}</h3>
        {definition&&<p>Survey {definition.id}, revision {definition.revision}.</p>}
        <SurveyQuestions draft={preview}/>
        <p>Saving this draft does not publish it, open responses, or send anything.</p>
        <label className="role-checkbox"><input type="checkbox" name="confirmed" value="yes" required checked={checked}
          onChange={change=>setChecked(change.target.checked)}/> The draft contains only school-work questions and no sensitive personal information.</label>
        <button className="button primary" type="submit" disabled={!checked}>{busy?'Checking…':'Save reviewed draft'}</button>
        <button className="button secondary" type="button" onClick={()=>{setChecked(false);setPreview(null);}}>Back to editing</button>
      </fieldset>
      {note(result)}
      {result.receipt&&<p><a href={staffSurveyAuthorPath(school,result.receipt.id)}>Open saved draft</a></p>}
      {settled&&!result.receipt&&<p><a href={definition?staffSurveyAuthorPath(school,definition.id):staffSurveyHome(school)}>Check the survey before another attempt</a></p>}
    </form>}
  </>;
}

export function SurveyStateForm({scope,definition}:{scope:SurveyScope;definition:SurveyDefinition}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [checked,setChecked]=useState(false);
  const review=useContext(ExactDraftReviewContext);
  const [result,submit,busy]=useActionState<SurveySave,FormData>(async(prior,form)=>{
    const change=()=>changeReviewedSurveyState(scope,definition,form);
    const saved=await (review?review.run(prior,change):change());setChecked(false);return saved;
  },{kind:'idle'});
  const target=surveyChangeTarget(definition.state);
  if(!target||definition.revision>=Number.MAX_SAFE_INTEGER)return null;
  const settled=isSettled(result);
  return <form action={submit} className={styles.form} aria-label={target==='OPEN'?'Review survey publication':'Review permanent survey closure'}>
    <fieldset className={styles.form} disabled={!ready||busy||settled||(review!==null&&review.phase!=='ready')}>
      <legend>{target==='OPEN'?'Review survey publication':'Review permanent survey closure'}</legend>
      <input type="hidden" name="target" value={target}/>
      <p>{definition.title} · revision {definition.revision} · {staffSurveyStateLabel[definition.state]} to {staffSurveyStateLabel[target]}.</p>
      <p>{target==='OPEN'?'Publication freezes the displayed saved questions and choice order, and opens this survey to eligible staff. It sends no notices.':
        'Closing stops new responses permanently. The survey cannot reopen. Where privacy rules allow, authorized staff can see combined counts only.'}</p>
      <label className="role-checkbox"><input name="confirmed" type="checkbox" value="yes" required checked={checked}
        onChange={change=>setChecked(change.target.checked)}/> I confirm this exact survey, current revision and change.</label>
      <button type="submit" className="button primary" disabled={!checked}>{busy?'Checking…':target==='OPEN'?'Publish reviewed survey':'Close reviewed survey permanently'}</button>
    </fieldset>
    {note(result)}
    {settled&&<p><a href={staffSurveyAuthorPath(scope.school,scope.survey)}>Reload this survey</a></p>}
  </form>;
}
