'use client';
import {useEffect,useRef,useState} from 'react';
import type {WithdrawalIntent,WithdrawalReceipt} from '../../../../../../lib/withdrawal-lifecycle-contracts';
import type {WithdrawalPrepared,WithdrawalOutcome} from '../../../../../../lib/withdrawal-lifecycle-workflow';
import {prepareExactWithdrawal,confirmExactWithdrawal,recoverExactWithdrawal,readExactWithdrawalReceipt} from './actions';

function Evidence({value}:{value:WithdrawalIntent|WithdrawalReceipt}){
  const receipt='approvalId'in value?value:null,intent=receipt?receipt.intent:value as WithdrawalIntent;
  return <dl>
    <dt>Exact intent ID</dt><dd><code>{intent.intentId}</code></dd>
    <dt>Recorded revision</dt><dd>{intent.revision}</dd>
    <dt>Reviewed school day</dt><dd>{intent.reviewedOn}</dd>
    <dt>Reviewed time zone</dt><dd>{intent.reviewedTimezone}</dd>
    <dt>First excluded school-local day</dt><dd>{intent.effectiveOn}</dd>
    <dt>Frozen onset (UTC)</dt><dd>{intent.effectiveOnset}</dd>
    {receipt&&<><dt>Recorded approval ID</dt><dd><code>{receipt.approvalId}</code></dd>
      <dt>Recorded approval instant (UTC)</dt><dd>{receipt.approvedAt}</dd></>}
  </dl>;
}
export function WithdrawalForm({selection,author,reviewer,current,scopeLabel,fenced}:{
  selection:string;author:boolean;reviewer:boolean;current:WithdrawalIntent|null;scopeLabel:string;fenced:boolean;
}){
  const [mode,setMode]=useState<'author'|'reviewer'>(author?'author':'reviewer');
  const [day,setDay]=useState(''),[intentId,setIntentId]=useState(''),[revision,setRevision]=useState('');
  const [receiptNotice,setReceiptNotice]=useState<string|null>(null);
  const [prepared,setPrepared]=useState<WithdrawalPrepared|null>(null);
  const [outcome,setOutcome]=useState<WithdrawalOutcome|null>(null),[busy,setBusy]=useState(false);
  const [locked,setLocked]=useState(false);
  const active=useRef(true),running=useRef(false),attempted=useRef(false);
  useEffect(()=>{
    active.current=true;
    const clear=()=>{
      active.current=false;setPrepared(null);setOutcome(null);setDay('');setIntentId('');setRevision('');setReceiptNotice(null);setLocked(true);
    };
    const visibility=()=>{if(document.visibilityState==='hidden')clear();};
    window.addEventListener('pagehide',clear);document.addEventListener('visibilitychange',visibility);
    return()=>{active.current=false;window.removeEventListener('pagehide',clear);document.removeEventListener('visibilitychange',visibility);};
  },[]);
  async function prepare(){
    if(fenced||running.current||attempted.current||!active.current)return;
    running.current=true;setBusy(true);setOutcome(null);setPrepared(null);
    try{
      const request=mode==='reviewer'?{kind:'approval',selection,intentId}:
        current?{kind:'revision',selection,effectiveOn:day,intentId:current.intentId,revision:current.revision}:
          {kind:'draft',selection,effectiveOn:day};
      const result=await prepareExactWithdrawal(request);if(active.current)setPrepared(result);
    }catch{if(active.current)setPrepared({kind:'unavailable',message:'This exact review is unavailable.'});}
    finally{running.current=false;if(active.current)setBusy(false);}
  }
  async function confirm(){
    if(fenced||prepared?.kind!=='ready'||running.current||attempted.current||!active.current)return;
    attempted.current=true;running.current=true;setBusy(true);setOutcome(null);
    try{const result=await confirmExactWithdrawal({selection:prepared.selection,confirmed:true});
      if(active.current)setOutcome(result);
    }catch{if(active.current)setOutcome({kind:'uncertain',message:'The result could not be verified. Do not resubmit.'});}
    finally{running.current=false;if(active.current)setBusy(false);}
  }
  async function recover(){
    if(prepared?.kind!=='ready'||!attempted.current||running.current||!active.current)return;
    running.current=true;setBusy(true);
    try{const result=await recoverExactWithdrawal({selection:prepared.selection});
      if(active.current)setOutcome(result);
    }catch{if(active.current)setOutcome({kind:'uncertain',message:'The recorded evidence could not be verified. Do not resend.'});}
    finally{running.current=false;if(active.current)setBusy(false);}
  }
  async function checkKnownReceipt(){
    const value=Number(revision);
    if(running.current||attempted.current||!active.current||!reviewer||! /^[1-9][0-9]{0,15}$/.test(revision)||!Number.isSafeInteger(value))return;
    running.current=true;setBusy(true);setReceiptNotice(null);
    try{
      const receipt=await readExactWithdrawalReceipt({selection,intentId,revision:value});
      if(active.current){
        if(receipt)setOutcome({kind:'recorded',evidence:receipt,recovered:true});
        else setReceiptNotice('No exact receipt could be verified for this reviewer, scope and revision.');
      }
    }catch{if(active.current)setReceiptNotice('No exact receipt could be verified.');}
    finally{running.current=false;if(active.current)setBusy(false);}
  }
  if(locked)return <p role="status">This private review was cleared. Reopen the student record to review current evidence.</p>;
  if(outcome?.kind==='recorded')return <section aria-label="Recorded evidence">
    <h3>{outcome.recovered?'Matching recorded evidence recovered':'Confirmed recorded evidence'}</h3>
    <p>{outcome.recovered?'A matching historical record was found. This alone does not establish which submission created it.':
      'The exact response matched a fresh authorized read of the recorded evidence.'}</p>
    <Evidence value={outcome.evidence}/>
    <p>This is historical evidence only, not a current enrollment status.</p>
  </section>;
  return <section aria-label="Exact withdrawal action" aria-busy={busy}>
    {fenced&&<p role="status">An earlier request for this exact scope is unresolved in this account session, or new review capacity is unavailable. Inspect recorded evidence only. No new mutation is offered.</p>}
    {author&&reviewer&&!prepared&&<fieldset disabled={busy||attempted.current}>
      <legend>Choose your action</legend>
      <label><input type="radio" name="withdrawal-mode" checked={mode==='author'} onChange={()=>setMode('author')}/> Draft author</label>
      <label><input type="radio" name="withdrawal-mode" checked={mode==='reviewer'} onChange={()=>setMode('reviewer')}/> Independent reviewer</label>
    </fieldset>}
    {!prepared||prepared.kind!=='ready'?<>
      <form onSubmit={event=>{event.preventDefault();void prepare();}}>
        {mode==='author'?<>
          <h3>{fenced?'Read latest authored evidence':current?'Review a new revision of your latest authored intent':'Prepare an exact withdrawal draft'}</h3>
          {current&&<Evidence value={current}/>}
          {!fenced&&<><label>First excluded school-local day <input type="date" required value={day} onChange={e=>setDay(e.currentTarget.value)} disabled={busy}/></label>
          <p>The school will validate that this date is strictly after its current local day and, for a placement, within the exact academic year.</p></>}
        </>:<>
          <h3>{fenced?'Read exact reviewer receipt':'Review an independently authored intent'}</h3>
          <label>Known exact intent ID <input type="text" required maxLength={36} autoComplete="off"
            value={intentId} onChange={e=>setIntentId(e.currentTarget.value)} disabled={busy}/></label>
          <p>Enter the exact ID provided by the draft author. You cannot approve your own latest draft. No list or search is available.</p>
        </>}
        {!fenced&&<button className="button" disabled={busy||attempted.current} type="submit">Prepare review</button>}
      </form>
      {mode==='reviewer'&&<div><h3>Check an already recorded receipt</h3><label>Known exact revision <input type="text" inputMode="numeric" maxLength={16} value={revision} onChange={e=>setRevision(e.currentTarget.value)} disabled={busy}/></label>
        <button type="button" className="button secondary" disabled={busy||attempted.current} onClick={()=>void checkKnownReceipt()}>Read exact receipt only</button>
        {receiptNotice&&<p role="status">{receiptNotice}</p>}</div>}
      {prepared?.kind==='unavailable'&&<p role="status">{prepared.message}</p>}
    </>:<>
      <h3>Confirm exact {prepared.change.kind==='approval'?'independent approval':prepared.change.kind==='revision'?'draft revision':'draft'}</h3>
      <p>Scope: {scopeLabel}</p>
      {prepared.change.kind==='approval'?<Evidence value={prepared.change.intent}/>:<>
        {prepared.change.kind==='revision'&&<Evidence value={prepared.change.prior}/>}
        <p>Proposed first excluded school-local day: <strong>{prepared.change.effectiveOn}</strong></p>
        <p>This will append a new immutable record, not approve or remove enrollment history.</p>
      </>}
      {!fenced&&!attempted.current&&<><button className="button" type="button" disabled={busy} onClick={()=>void confirm()}>Confirm once</button>
        <button className="button secondary" type="button" disabled={busy} onClick={()=>setPrepared(null)}>Cancel review</button></>}
      {attempted.current&&<><p role="status">{outcome?.message??'Checking the exact recorded evidence. Do not resubmit.'}</p>
        <button className="button secondary" type="button" disabled={busy} onClick={()=>void recover()}>Check recorded evidence only</button></>}
    </>}
  </section>;
}
