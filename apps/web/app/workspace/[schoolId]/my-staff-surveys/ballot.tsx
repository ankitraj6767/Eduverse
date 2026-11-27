'use client';

import { useEffect,useRef,useState,useSyncExternalStore,useTransition } from 'react';
import { ballotContainsPicks,type MySurveyQuestion } from '../../../../lib/my-staff-survey-contracts';
import { confirmStaffBallot,prepareStaffBallot,type PreparedStaffBallot,type StaffBallotOutcome } from './actions';
import styles from './surveys.module.css';

const subscribe=()=>()=>{},client=()=>true,server=()=>false;
export function ConfidentialBallot({school,selection,questions,statusUrl}:{school:string;selection:string;questions:MySurveyQuestion[];statusUrl:string}){
  const hydrated=useSyncExternalStore(subscribe,client,server);
  const [picks,choose]=useState<number[]>(()=>questions.map(()=>-1));
  const [review,setReview]=useState<PreparedStaffBallot>();
  const [outcome,reply]=useState<StaffBallotOutcome>();
  const [checked,check]=useState(false);
  const [pending,start]=useTransition();
  const busy=useRef(false);
  const heading=useRef<HTMLHeadingElement>(null);
  const reviewing=review?.kind==='ready';
  useEffect(()=>{if(reviewing)heading.current?.focus();},[reviewing]);

  if(outcome?.kind==='saved')return <div role="status" className="success">
    <p>Response submitted. Your selections are not displayed.</p><a href={outcome.statusUrl}>View submission status</a>
  </div>;
  if(outcome?.kind==='denied')return <>
    <p className="alert" role="alert">{outcome.message}</p><p><a href={statusUrl}>View submission status</a></p>
  </>;
  if(review?.kind==='ready')return <section aria-labelledby="confidential-review">
    <h3 id="confidential-review" tabIndex={-1} ref={heading}>Review confidential choices</h3>
    {!outcome&&<ol className={styles.answers}>{review.selected.map(({prompt,choice},index)=><li key={index}>
      <strong>{prompt}</strong><p>{choice}</p></li>)}</ol>}
    <p>Only one completed response can be recorded. You won’t be able to edit it after submitting.</p>
    <form onSubmit={(event)=>{
      event.preventDefault();
      if(!hydrated||!checked||busy.current)return;
      busy.current=true;
      start(async()=>{
        try{
          const result=await confirmStaffBallot({school,selection:review.selection,confirmed:true});
          if(result.kind!=='error'){choose([]);setReview(undefined);check(false);}
          else choose([]);
          reply(result);
        }catch{choose([]);reply({kind:'error',message:'We could not verify the receipt. Retry this same reviewed ballot, not a duplicate.'});}
        finally{busy.current=false;}
      });
    }}>
      <fieldset disabled={!hydrated||pending}><legend>Confirm this exact response</legend>
        <label><input type="checkbox" checked={checked} onChange={(event)=>check(event.target.checked)}/>{' '}
          I understand this is confidential, not anonymous, and confirm these choices.</label>
        <p className={styles.actions}><button className="button" disabled={!checked} type="submit">
          {pending?'Submitting…':outcome?'Retry same response':'Submit confidential response'}</button>
          {!outcome&&<button className="button secondary" type="button" onClick={()=>{setReview(undefined);check(false);}}>Edit selections</button>}
        </p>
      </fieldset>
    </form>
    {outcome&&<p className="alert" role="alert">{outcome.message}</p>}
  </section>;

  return <form aria-label="Choose your staff survey responses" onSubmit={(event)=>{
    event.preventDefault();
    if(!hydrated||busy.current||review?.kind==='denied'||!ballotContainsPicks(questions,picks))return;
    busy.current=true;
    start(async()=>{
      try{const prepared=await prepareStaffBallot({school,selection,picks});
        if(prepared.kind==='denied')choose([]);
        setReview(prepared);
      }catch{setReview({kind:'error',message:'The review could not be prepared. No answers were submitted.'});}
      finally{busy.current=false;}
    });
  }}>
    {review?.kind!=='denied'&&<>
      <p>Choose exactly one published answer for each question. Do not include personal information.</p>
      {questions.map(({prompt,choices},index)=><fieldset key={index} className={styles.question} disabled={!hydrated||pending}>
        <legend>{index+1}. {prompt}</legend>
        {choices.map((label,choice)=><label className={styles.option} key={choice}>
          <input type="radio" name={'question-'+index} checked={picks[index]===choice} required
            onChange={()=>choose((previous)=>previous.map((value,i)=>index===i?choice:value))}/> {label}
        </label>)}
      </fieldset>)}
      <button className="button" type="submit" disabled={!hydrated||pending||!ballotContainsPicks(questions,picks)}>
        {pending?'Preparing…':'Review responses'}</button>
    </>}
    {review&&<p className="alert" role="alert">{review.message}</p>}
    {review?.kind==='denied'&&<p><a href={statusUrl}>View submission status</a></p>}
  </form>;
}
