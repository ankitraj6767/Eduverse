'use client';
import {useActionState,useState,useSyncExternalStore} from 'react';
import {saveReviewedParticipation,checkReviewedParticipation,type ParticipationResult} from './record-actions';
const subscribe=()=>()=>{};
const clientReady=()=>true,serverReady=()=>false;
export function ReviewedParticipationRecord({ticket}:{ticket:string}){
  const ready=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [preview,setPreview]=useState(false),[checked,setChecked]=useState(false);
  const [result,submit,busy]=useActionState<ParticipationResult,FormData>(async(previous,form)=>{
    if(form.has('observe')){
      if(previous.kind!=='uncertain'||!previous.observationTicket||form.getAll('observe').length!==1||form.get('observe')!=='yes')return previous;
      try{return await checkReviewedParticipation(previous.observationTicket);}
      catch{return {kind:'uncertain',message:'Unable to confirm the exact marker. Do not resend.'};}
    }
    if(previous.kind!=='idle'||!preview||!checked)return previous;
    setChecked(false);
    try{return await saveReviewedParticipation(ticket,form);}
    catch{return {kind:'uncertain',message:'Unable to confirm the exact marker. Do not resend.'};}
  },{kind:'idle'});
  const locked=result.kind!=='idle';
  return <>
    {!locked&&<p role="status">No participation marker is recorded. This does not mean the learner did not participate.</p>}
    {!preview&&<button type="button" disabled={!ready||busy||locked} onClick={()=>setPreview(true)}>Review positive participation marker</button>}
    {preview&&<form action={submit} aria-label="Record reviewed participation">
      <fieldset disabled={!ready||busy||locked}>
        <legend>Confirm this exact learner, group, activity and school date above</legend>
        <p>Record one positive participation observation only. This is not attendance, absence or an assessment and does not release information to families.</p>
        <label><input name="confirm" type="checkbox" value="yes" checked={checked} required onChange={e=>setChecked(e.target.checked)}/> I confirm the positive observation for this exact scope.</label>
        <button type="submit" disabled={!checked}>{busy?'Checking…':'Record reviewed positive marker'}</button>
        <button type="button" onClick={()=>{setChecked(false);setPreview(false);}}>Cancel review</button>
      </fieldset>
    </form>}
    {result.message&&<p role={result.kind==='saved'||result.kind==='observed'?'status':'alert'}>{result.message}</p>}
    {result.kind==='uncertain'&&result.observationTicket&&<form action={submit} aria-label="Check exact marker without recording">
      <button type="submit" name="observe" value="yes" disabled={!ready||busy}>Check exact marker without recording</button>
    </form>}
  </>;
}
