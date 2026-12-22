'use client';
import {useActionState,useState} from 'react';
import {checkKnownSupervisorIssue,checkReviewedSupervisorIssue,issueReviewedSupervisorGrant,reviewRouteSupervisorIssue,
  type IssueResult,type ReviewResult} from './actions';
import type {RecordedIssueReceipt} from '../../../../../../../lib/transport-supervisor-issue';

function RecordedIssue({receipt}:{receipt:RecordedIssueReceipt}){
  return <section aria-label="Recorded supervisor operation">
    <h3>Recorded supervisor operation</h3>
    <p>Operation ID: <code style={{overflowWrap:'anywhere'}}>{receipt.operationId}</code></p>
    <p>Account identifier: <bdi>{receipt.subject}</bdi></p>
    <p>Reviewed route revision: {receipt.expectedRouteRevision}</p>
    <p role="status">Recorded grant: {receipt.revoked?'Revoked (terminal)':'Active flag recorded'}</p>
    <p>This is the recorded operation's current flag, not proof of the account's continuing route permission.</p>
  </section>;
}

export function SupervisorIssueForm({school,route}:{school:string;route:string}){
  const [result,submit,busy]=useActionState<ReviewResult,FormData>(
    (_previous,form)=>reviewRouteSupervisorIssue(school,route,form),{kind:'idle'});
  if(result.kind==='review')return <section aria-labelledby="issue-review">
    <h2 id="issue-review">Review exact route supervisor grant</h2>
    <p>Route: <bdi>{result.label}</bdi> ({result.code})</p>
    <p>Account identifier: <bdi>{result.subject}</bdi></p>
    <p>Operation ID: <code style={{overflowWrap:'anywhere'}}>{result.operationId}</code> (keep this reference if confirmation is interrupted)</p>
    <p>The account must already have the assigned-route permission in this school. Eligibility is checked when you confirm; this review does not verify account identity or grant access.</p>
    <p>This grants access only to this published route. It does not grant a school role, learner records or unrelated route access.</p>
    <ConfirmIssue key={result.ticket} school={school} route={route} ticket={result.ticket}/>
  </section>;
  return <form action={submit} aria-label="Review known supervisor account">
    <fieldset disabled={busy}>
      <label>Exact account identifier<input name="subject" type="text" required maxLength={255} autoComplete="off"/></label>
      <p className="hint">Use the exact account identifier already supplied by your school. Do not enter a guessed name or email address.</p>
      <button type="submit" className="button secondary">{busy?'Checking route…':'Review supervisor grant'}</button>
    </fieldset>
    {'message' in result&&<p role="status">{result.message}</p>}
  </form>;
}

function ConfirmIssue({school,route,ticket}:{school:string;route:string;ticket:string}){
  const [result,submit,busy]=useActionState<IssueResult,FormData>(
    (_previous,form)=>issueReviewedSupervisorGrant(school,route,ticket,form),{kind:'idle'});
  const [manual,check,checking]=useActionState<IssueResult,FormData>(
    ()=>checkReviewedSupervisorIssue(school,route,ticket),{kind:'idle'});
  const interrupted=result.kind!=='idle'&&result.kind!=='invalid';
  const observed=manual.kind!=='idle'?manual:result;
  return <>
    <form action={submit} aria-label="Confirm exact supervisor grant">
      {!interrupted&&<fieldset disabled={busy}>
        <label><input name="confirmed" value="yes" type="checkbox" required/> Confirm access to this exact route for this account</label>
        <button type="submit" className="button">{busy?'Checking grant…':'Grant supervisor access'}</button>
      </fieldset>}
    </form>
    {!busy&&interrupted&&<form action={check} aria-label="Check recorded reviewed operation">
      <button type="submit" className="button secondary" disabled={checking}>{checking?'Checking recorded operation…':'Check recorded operation (read-only)'}</button>
      <p>No issuance request will be resent. An unverified receipt does not prove that an attempt never committed.</p>
    </form>}
    {!busy&&!checking&&(observed.kind==='recorded'?<RecordedIssue receipt={observed.receipt}/>:
      'message' in observed?<p role="status">{observed.message}</p>:null)}
  </>;
}

export function KnownIssueReceiptForm({school,route}:{school:string;route:string}){
  const [show,setShow]=useState(false);
  const [result,submit,busy]=useActionState<IssueResult,FormData>(async(_previous,form)=>{
    const observed=await checkKnownSupervisorIssue(school,route,form);setShow(true);return observed;
  },{kind:'idle'});
  return <section aria-labelledby="known-supervisor-operation">
    <h2 id="known-supervisor-operation">Check a known operation receipt</h2>
    <p>Use the exact operation ID from an earlier review. Only your own recorded operation in this route can be checked. Nothing is issued or revoked by this form.</p>
    <form action={submit} aria-label="Check known supervisor operation">
      <fieldset disabled={busy}>
        <label>Known operation UUID<input name="operation" type="text" required maxLength={36} autoComplete="off"
          onChange={()=>setShow(false)}/></label>
        <button type="submit" className="button secondary">{busy?'Checking…':'Check known operation (read-only)'}</button>
      </fieldset>
    </form>
    {!busy&&show&&(result.kind==='recorded'?<RecordedIssue receipt={result.receipt}/>:
      'message' in result?<p role="status">{result.message}</p>:null)}
  </section>;
}
