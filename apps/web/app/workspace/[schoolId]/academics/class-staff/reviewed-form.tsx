'use client';
import {useActionState,useState} from 'react';
import {probeReviewedClassStaff,reviewClassStaffChange,confirmClassStaffChange,checkReviewedClassStaff,checkKnownClassStaffOperation,
  type StaffInspectionResult,type StaffReviewResult,type StaffChangeResult} from './reviewed-actions';
import type {ClassStaffScope} from '../../../../../lib/class-staff-inspection-contracts';
import type {ClassStaffChangeReceipt,StoredClassStaffState} from '../../../../../lib/class-staff-reviewed-contracts';

const label=(state:StoredClassStaffState)=>({ABSENT:'Not assigned',VIEW:'Assigned without marking flag',MARK:'Assigned with marking flag'})[state];
function Receipt({receipt}:{receipt:ClassStaffChangeReceipt}){
  return <section aria-label="Historical class staff transition">
    <h3>Recorded historical transition</h3>
    <p>Operation ID: <code style={{overflowWrap:'anywhere'}}>{receipt.operationId}</code></p>
    <p>Account identifier: <bdi>{receipt.subject}</bdi></p>
    <p>Reviewed state: {label(receipt.expectedState)} (revision {receipt.expectedRevision})</p>
    <p role="status">Recorded result: {label(receipt.desiredState)} (revision {receipt.resultRevision})</p>
    <p>This historical receipt is not the current assignment or proof of effective attendance permission. It does not establish a school role.</p>
  </section>;
}

export function ReviewedClassStaffForm({scope}:{scope:ClassStaffScope}){
  const [result,probe,pending]=useActionState<StaffInspectionResult,FormData>(
    (_previous,form)=>probeReviewedClassStaff(scope,form),{kind:'idle'});
  return <section className="panel" aria-labelledby="reviewed-staff">
    <h2 id="reviewed-staff">Check reviewed assignment availability</h2>
    <p>Use an exact account identifier already known to you. No school member search or assignment change occurs during this check.</p>
    {result.kind==='inspected'?<Choose scope={scope} key={result.ticket} inspected={result}/>:<>
      <form action={probe} aria-label="Check reviewed class staff availability">
        <fieldset disabled={pending}>
          <label>Exact account identifier<input name="subject" required maxLength={255} autoComplete="off" spellCheck={false}/></label>
          <p><button type="submit" className="button secondary">{pending?'Checking…':'Check reviewed assignment'}</button></p>
        </fieldset>
      </form>
      {'message' in result&&<p role="status">{result.message}</p>}
    </>}
  </section>;
}

function Choose({scope,inspected}:{scope:ClassStaffScope;inspected:Extract<StaffInspectionResult,{kind:'inspected'}>}){
  const [result,choose,pending]=useActionState<StaffReviewResult,FormData>(
    (_previous,form)=>reviewClassStaffChange(scope,inspected.ticket,form),{kind:'idle'});
  if(result.kind==='reviewed')return <Confirm scope={scope} key={result.ticket} reviewed={result}/>;
  return <section aria-label="Choose reviewed assignment state">
    <p>Active account identifier: <bdi>{inspected.subject}</bdi></p>
    <p>Recorded state: {label(inspected.snapshot.state)} (revision {inspected.snapshot.revision})</p>
    {inspected.choices.length?<form action={choose} aria-label="Choose desired assignment state">
      <fieldset disabled={pending}><legend>Desired recorded state</legend>
        {inspected.choices.map(state=><label key={state}><input type="radio" name="desired" value={state} required/>{label(state)}</label>)}
        <p><button type="submit" className="button secondary">{pending?'Checking…':'Review selected change'}</button></p>
      </fieldset>
    </form>:<p role="status">No eligible assignment transition is available.</p>}
    {'message' in result&&<p role="status">{result.message}</p>}
  </section>;
}

function Confirm({scope,reviewed}:{scope:ClassStaffScope;reviewed:Extract<StaffReviewResult,{kind:'reviewed'}>}){
  const [result,submit,pending]=useActionState<StaffChangeResult,FormData>(
    (_previous,form)=>confirmClassStaffChange(scope,reviewed.ticket,form),{kind:'idle'});
  const [manual,check,checking]=useActionState<StaffChangeResult,FormData>(
    ()=>checkReviewedClassStaff(scope,reviewed.ticket),{kind:'idle'});
  const interrupted=result.kind!=='idle'&&result.kind!=='invalid';
  const seen=manual.kind!=='idle'?manual:result;
  return <section aria-label="Confirm reviewed class staff transition">
    <p>Account identifier: <bdi>{reviewed.subject}</bdi></p>
    <p>Reviewed state: {label(reviewed.snapshot.state)} (revision {reviewed.snapshot.revision})</p>
    <p>Desired recorded state: {label(reviewed.desiredState)}</p>
    <p>Operation ID: <code style={{overflowWrap:'anywhere'}}>{reviewed.operationId}</code> (keep this reference if interrupted)</p>
    <p>This only changes the recorded assignment for the selected school, academic year and class, not any separate school role.</p>
    {!interrupted&&<form action={submit} aria-label="Confirm exact assignment change">
      <fieldset disabled={pending}><label><input type="checkbox" name="confirmed" value="yes" required/> Confirm this exact recorded state change</label>
        <p><button type="submit" className="button">{pending?'Checking…':'Apply reviewed change'}</button></p>
      </fieldset>
    </form>}
    {!pending&&interrupted&&<form action={check} aria-label="Check recorded reviewed assignment">
      <button type="submit" className="button secondary" disabled={checking}>{checking?'Checking…':'Check recorded operation (read-only)'}</button>
      <p>No change is resent. An unverified receipt does not establish that the attempted change never committed.</p>
    </form>}
    {!pending&&!checking&&(seen.kind==='recorded'?<Receipt receipt={seen.receipt}/>:'message'in seen?<p role="status">{seen.message}</p>:null)}
  </section>;
}

export function KnownClassStaffOperationForm({scope}:{scope:ClassStaffScope}){
  const [show,setShow]=useState(false);
  const [result,check,pending]=useActionState<StaffChangeResult,FormData>(async(_previous,form)=>{
    const value=await checkKnownClassStaffOperation(scope,form);setShow(true);return value;
  },{kind:'idle'});
  return <section className="panel" aria-labelledby="known-staff-operation">
    <h2 id="known-staff-operation">Check a known operation receipt</h2>
    <p>Enter an earlier operation ID. Only your own recorded operation in this exact class may be checked. Nothing is changed.</p>
    <form action={check} aria-label="Check known reviewed assignment operation">
      <fieldset disabled={pending}>
        <label>Known operation UUID<input name="operation" required maxLength={36} autoComplete="off" onChange={()=>setShow(false)}/></label>
        <p><button className="button secondary" type="submit">{pending?'Checking…':'Check known operation (read-only)'}</button></p>
      </fieldset>
    </form>
    {!pending&&show&&(result.kind==='recorded'?<Receipt receipt={result.receipt}/>:'message'in result?<p role="status">{result.message}</p>:null)}
  </section>;
}
