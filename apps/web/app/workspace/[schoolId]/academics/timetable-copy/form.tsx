'use client';
import {useActionState} from 'react';
import {confirmTimetableCopy} from './actions';
import type {CopyOutcome} from '../../../../../lib/reviewed-timetable-copy-contracts';

export function ConfirmTimetableCopy({school,ticket,checkHref}:{school:string;ticket:string;checkHref:string}){
  const [state,submit,pending]=useActionState<CopyOutcome|{kind:'idle'},FormData>(async(old,form)=>{
    if(old.kind!=='idle')return old;
    try{return await confirmTimetableCopy(school,ticket,form);}
    catch{return {kind:'uncertain'};}
  },{kind:'idle'});
  const blocked=pending||state.kind!=='idle';
  return <section className="panel" aria-labelledby="confirm-copy">
    <h2 id="confirm-copy">Confirm whole timetable copy</h2>
    <p>This copies the reviewed periods into this empty future term only. Existing term periods and source records cannot be changed here. Native staff and room availability will be checked again.</p>
    <form action={submit} onSubmit={event=>{if(blocked)event.preventDefault();}} aria-label="Confirm timetable copy">
      <input type="hidden" name="confirm" value="copy"/>
      <button type="submit" className="button" disabled={blocked}>{pending?'Checking and copying…':'Confirm copy into target term'}</button>
    </form>
    {state.kind==='verified'?<><p role="status" className="success">Recorded copy verified: {state.count} periods.</p>
      <p>{state.otherPeriods?'The target also contains other periods. This verifies only the recorded copy.':'No other target periods were observed in the verified read-back.'}</p></>:
      state.kind==='uncertain'?<p role="alert" className="alert">The exact copy could not be confirmed. It might already be recorded. Do not submit it again; check the current review and target timetable.</p>:
      state.kind==='stale'?<p role="alert" className="alert">This review is stale or cannot be copied. Review the exact terms again before taking any further action.</p>:
      state.kind==='unavailable'?<p role="alert" className="alert">The current manager permission or exact review could not be verified. No copy was submitted.</p>:null}
    {state.kind!=='idle'&&<p><a className="text-link" href={checkHref}>Check the current term review</a></p>}
  </section>;
}
