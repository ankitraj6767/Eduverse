'use client';
import {useActionState,useState} from 'react';
import {reviewCampusIssue,confirmCampusIssue,checkCampusIssueIntent,reviewCampusRevoke,confirmCampusRevoke,checkCampusRevokeReview,checkCampusGrantFlag,
  type CampusGrantResult,type CampusIssueReviewResult,type CampusRevokeReviewResult} from './actions';

function Flag({result}:{result:Extract<CampusGrantResult,{kind:'recorded'}>}){
  return <section aria-label="Recorded campus grant flag">
    <h3>{result.intentVerified?'Matching reviewed grant intent observed':'Recorded grant reference observed'}</h3>
    <p>Campus UUID: <bdi>{result.campus}</bdi></p><p>Grant UUID: <bdi>{result.flag.id}</bdi></p>
    <p role="status">{result.flag.revoked?'Revoked (terminal recorded flag)':'Not revoked (recorded flag)'}</p>
    <p>{result.intentVerified?'The native exact intent proof matched when observed.':'This flag does not prove the identity of the recipient or a prior issuance intent.'} It does not prove current effective access or identify who issued or revoked the grant.</p>
  </section>;
}
function CampusReference(){
  return <label>Known campus UUID<input name="campus" required maxLength={36} autoComplete="off" spellCheck={false}/></label>;
}
function GrantReference(){
  return <label>Known grant UUID<input name="grant" required maxLength={36} autoComplete="off" spellCheck={false}/></label>;
}

export function CampusIssueForm({school}:{school:string}){
  const [result,review,busy]=useActionState<CampusIssueReviewResult,FormData>((_previous,form)=>reviewCampusIssue(school,form),{kind:'idle'});
  return <section className="panel" aria-labelledby="issue-campus-grant">
    <h2 id="issue-campus-grant">Review grant for a known account</h2>
    {result.kind==='reviewed'?<section aria-label="Reviewed campus issuance">
      <p>Exact campus UUID: <bdi>{result.campus}</bdi></p>
      <p>Account identifier supplied: <bdi>{result.subject}</bdi></p>
      <p>Operation and grant UUID: <bdi>{result.operationId}</bdi> (keep this reference if interrupted)</p>
      <p>The native review checked current eligibility for this known account and active campus. It is not an assurance of continuing eligibility or a reservation. No grant was issued by the review.</p>
      <Confirm school={school} ticket={result.ticket} intent key={result.ticket}/>
    </section>:<form action={review} aria-label="Review exact known campus grant">
      <fieldset disabled={busy}>
        <CampusReference/>
        <label>Exact known account identifier<input name="subject" required maxLength={255} autoComplete="off" spellCheck={false}/></label>
        <p>No member or campus search is performed. Use references already supplied to you.</p>
        <button className="button secondary" type="submit">{busy?'Checking…':'Review known account grant'}</button>
      </fieldset>
      {'message'in result&&<p role="status">{result.message}</p>}
    </form>}
  </section>;
}
export function CampusRevokeForm({school}:{school:string}){
  const [result,review,busy]=useActionState<CampusRevokeReviewResult,FormData>((_previous,form)=>reviewCampusRevoke(school,form),{kind:'idle'});
  return <section className="panel" aria-labelledby="revoke-campus-grant">
    <h2 id="revoke-campus-grant">Review exact known grant revocation</h2>
    {result.kind==='reviewed'?<section aria-label="Reviewed terminal campus revocation">
      <p>Campus UUID: <bdi>{result.campus}</bdi></p><p>Grant UUID: <bdi>{result.grant}</bdi></p>
      <p>Recorded flag: not revoked when reviewed. This reference does not identify an account. Confirm only if these exact references are correct; revocation is terminal.</p>
      <Confirm school={school} ticket={result.ticket} intent={false} key={result.ticket}/>
    </section>:result.kind==='recorded'?<Flag result={result}/>:<form action={review} aria-label="Review exact known campus grant revocation">
      <fieldset disabled={busy}><CampusReference/><GrantReference/>
        <button className="button secondary" type="submit">{busy?'Checking…':'Review known grant for revocation'}</button>
      </fieldset>
      {'message'in result&&<p role="status">{result.message}</p>}
    </form>}
  </section>;
}
function Confirm({school,ticket,intent}:{school:string;ticket:string;intent:boolean}){
  const [result,submit,busy]=useActionState<CampusGrantResult,FormData>((_previous,form)=>
    intent?confirmCampusIssue(school,ticket,form):confirmCampusRevoke(school,ticket,form),{kind:'idle'});
  const [manual,check,checking]=useActionState<CampusGrantResult,FormData>(()=>
    intent?checkCampusIssueIntent(school,ticket):checkCampusRevokeReview(school,ticket),{kind:'idle'});
  const attempted=result.kind!=='idle'&&result.kind!=='invalid',seen=manual.kind!=='idle'?manual:result;
  return <>
    {!attempted&&<form action={submit} aria-label={intent?'Confirm exact campus issuance':'Confirm terminal campus revocation'}>
      <fieldset disabled={busy}>
        <label><input name="confirmed" value="yes" type="checkbox" required/> {intent?'Confirm grant for this exact account and campus':'Confirm terminal revocation of this exact grant'}</label>
        <p><button type="submit" className="button">{busy?'Checking…':intent?'Issue reviewed grant':'Revoke reviewed grant'}</button></p>
      </fieldset>
    </form>}
    {!busy&&attempted&&<form action={check} aria-label="Check recorded reviewed grant">
      <button className="button secondary" type="submit" disabled={checking}>{checking?'Checking…':'Check recorded result (read-only)'}</button>
      <p>No issuance or revocation is resent. An unavailable receipt does not prove that a previous attempt failed. A known grant flag alone does not confirm prior intent.</p>
    </form>}
    {!busy&&!checking&&(seen.kind==='recorded'?<Flag result={seen}/>:'message'in seen?<p role="status">{seen.message}</p>:null)}
  </>;
}
export function KnownCampusFlagForm({school}:{school:string}){
  const [show,setShow]=useState(false);
  const [result,check,busy]=useActionState<CampusGrantResult,FormData>(async(_previous,form)=>{
    const value=await checkCampusGrantFlag(school,form);setShow(true);return value;
  },{kind:'idle'});
  return <section className="panel" aria-labelledby="known-campus-grant-flag">
    <h2 id="known-campus-grant-flag">Check a known recorded grant flag</h2>
    <p>Use this after refresh, ticket expiry, retirement or eligibility change. It cannot confirm a particular issue intent and makes no grant changes.</p>
    <form action={check} onChange={()=>setShow(false)} aria-label="Check known campus grant flag">
      <fieldset disabled={busy}><CampusReference/><GrantReference/>
        <button type="submit" className="button secondary">{busy?'Checking…':'Check recorded flag (read-only)'}</button>
      </fieldset>
    </form>
    {!busy&&show&&(result.kind==='recorded'?<Flag result={result}/>:'message'in result?<p role="status">{result.message}</p>:null)}
  </section>;
}
