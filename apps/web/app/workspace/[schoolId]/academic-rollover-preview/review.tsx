'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import styles from '../homework/homework.module.css';
import type {RolloverReview} from './actions';

const subscribe=()=>()=>{};
const clientReady=()=>true,serverReady=()=>false;
const resultText:Record<Exclude<RolloverReview,'idle'>,string>={
  'invalid':'Confirm that you want to review these exact classes.',
  'changed':'The displayed preview changed or exceeded the supported size. Refresh before reviewing again.',
  'unavailable':'The exact review is unavailable. Refresh the preview before trying again.',
  'target-not-next':'The selected target is not a configured next year. Do not proceed from this preview.',
  'exceptions':'Exceptions remain. Check a known learner below to understand the exact reason before using any separate manual workflow.',
  'no-pending':'This preview includes no learners waiting for a new promotion to the selected target.',
  'individual-review':'No blocking exceptions were found in this preview. Consider eligible learners one at a time through the separate authorized workflow.',
};

export function RolloverCohortReview({check,refreshPath}:{
  check:(previous:RolloverReview,form:FormData)=>Promise<RolloverReview>;refreshPath:string;
}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [confirmed,setConfirmed]=useState(false);
  const [result,submit,busy]=useActionState<RolloverReview,FormData>(async(prior,form)=>{
    const next=await check(prior,form);
    setConfirmed(false);
    return next;
  },'idle');
  const interrupted=result==='changed'||result==='unavailable';
  return <section className="panel" aria-labelledby="rollover-review">
    <h2 id="rollover-review">Review this cohort snapshot</h2>
    <p>Recheck these exact classes and the displayed school date before deciding what to review individually.
      This does not approve a rollover, reserve a place, or change any records.</p>
    <form action={submit} aria-label="Review exact cohort snapshot" className={styles.form}>
      <fieldset className={styles.form} disabled={!ready||busy||interrupted}>
        <label className="role-checkbox">
          <input name="confirmCohortReview" type="checkbox" value="yes" checked={confirmed} required
            onChange={event=>setConfirmed(event.target.checked)}/> Recheck the displayed cohort.
        </label>
        <button type="submit" className="button secondary" disabled={!confirmed}>Recheck cohort for review</button>
      </fieldset>
      {busy&&<p role="status">Rechecking the exact preview…</p>}
      {!busy&&!confirmed&&result!=='idle'&&<p role={interrupted?'alert':'status'}>{resultText[result]}</p>}
      {!busy&&interrupted&&<p><a href={refreshPath}>Refresh this cohort preview</a></p>}
    </form>
  </section>;
}
