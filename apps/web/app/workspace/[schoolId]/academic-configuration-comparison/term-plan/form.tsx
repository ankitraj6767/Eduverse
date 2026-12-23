'use client';
import {useActionState,useRef,useSyncExternalStore} from 'react';
import {confirmTermCatalogue,checkTermCatalogueTicket,checkKnownTermCatalogue,reviewTermPlan,type TermPlanReviewResult} from './actions';
import type {CatalogueCopyResult,CatalogueCopyReview,CatalogueCopyScope,TermOptions} from '../../../../../lib/academic-term-catalogue-plan-contracts';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
function Outcome({result}:{result:CatalogueCopyResult}){
  if(result.kind==='idle')return null;
  if(result.kind==='recorded')return <section aria-label="Verified recorded term plan copy">
    <h3>Term plan copy recorded</h3><p role="status">{result.receipt.recordedTerms.length} exact generated terms and their historical receipt were verified.</p>
    <p>This is the recorded original copy, not proof of the target catalogue's current completeness. No learner placement, classes, subject groups, staffing or timetable was copied.</p>
    <ul>{result.receipt.recordedTerms.map(row=><li key={row.generatedTermId}>{row.label} · {row.startsOn} to {row.endsOn}</li>)}</ul>
    <p>Operation: <bdi>{result.receipt.operationId}</bdi></p>
  </section>;
  const message=result.kind==='invalid'?'Provide the exact confirmation or receipt references.':
    result.kind==='unavailable'?'A current review or required authority could not be verified. No copy is confirmed.':
      'The recorded copy could not be verified. This does not establish whether an interrupted request saved.';
  return <p role="status">{message}</p>;
}
export function ConfirmTermCatalogue({scope,review,ticket}:{scope:CatalogueCopyScope;review:CatalogueCopyReview;ticket:string}){
  const hydrated=useSyncExternalStore(subscribe,clientReady,serverReady);
  const attempted=useRef(false);
  const [result,submit,busy]=useActionState<CatalogueCopyResult,FormData>(async(_prior,data)=>{
    if(attempted.current)return {kind:'uncertain'};
    if(data.getAll('confirmed').length!==1||data.get('confirmed')!=='yes')return {kind:'invalid'};
    attempted.current=true;
    return confirmTermCatalogue(scope,ticket,data);
  },{kind:'idle'});
  const [observed,check,checking]=useActionState<CatalogueCopyResult,FormData>(()=>checkTermCatalogueTicket(scope,ticket),{kind:'idle'});
  const terminal=result.kind!=='idle'&&result.kind!=='invalid';
  return <section className="panel" aria-labelledby="term-catalogue-plan-review">
    <h2 id="term-catalogue-plan-review">Review exact next-year term plan generation</h2>
    <p>Source: {review.source.label}. Target: {review.target.label}.</p>
    <p>The server reviewed an empty, configured future next-year term plan. This is not a student rollover, a reservation or independent approval.</p>
    <p>Only the following complete term labels and explicitly supplied dates will be generated with fresh IDs. Classes, subjects, groups and assignments, learners, staff and other records stay unchanged.</p>
    <div className="table-scroll academic-table" role="region" aria-label="Exact reviewed source terms" tabIndex={0}>
      <table><thead><tr><th scope="col">Term label</th><th scope="col">Source dates (reference only)</th><th scope="col">Explicit target dates</th></tr></thead>
        <tbody>{review.terms.map(row=><tr key={row.sourceTermId}><td>{row.label}</td><td>{row.sourceStartsOn} to {row.sourceEndsOn}</td><td>{row.startsOn} to {row.endsOn}</td></tr>)}</tbody></table>
    </div>
    <details><summary>Exact operation references for receipt recovery</summary>
      <dl><dt>Operation ID</dt><dd><bdi>{review.operationId}</bdi></dd>
        <dt>Reviewed school day</dt><dd>{review.reviewedSchoolDay}</dd>
        <dt>Reviewed school timezone</dt><dd>{review.reviewedTimezone}</dd><dt>Review fingerprint</dt><dd style={{overflowWrap:'anywhere'}}>{review.expectedFingerprint}</dd></dl>
      <p>Keep these exact references for a read-only receipt check if the connection is interrupted.</p>
    </details>
    {!terminal&&<form action={submit} aria-label="Confirm exact term plan generation">
      <fieldset disabled={!hydrated||busy}>
        <label><input name="confirmed" value="yes" type="checkbox" required/> Confirm generating these exact terms in the selected empty target year</label>
        <p><button type="submit" className="button primary" disabled={!hydrated||busy}>{busy?'Checking and generating…':'Generate reviewed term plan'}</button></p>
      </fieldset>
    </form>}
    {!busy&&<Outcome result={result}/>}
    {terminal&&result.kind!=='recorded'&&!busy&&<form action={check} aria-label="Check historical term plan receipt">
      <p>No copy request will be resent. Only the exact recorded receipt will be checked.</p>
      <button type="submit" className="button secondary" disabled={!hydrated||checking}>{checking?'Checking…':'Check recorded receipt (read-only)'}</button>
    </form>}
    {!checking&&<Outcome result={observed}/>}
  </section>;
}
export function KnownTermCatalogueReceipt({scope}:{scope:CatalogueCopyScope}){
  const hydrated=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [result,check,busy]=useActionState<CatalogueCopyResult,FormData>((_prior,data)=>checkKnownTermCatalogue(scope,data),{kind:'idle'});
  return <section className="panel" aria-labelledby="known-catalogue-receipt">
    <h2 id="known-catalogue-receipt">Check an exact earlier term plan receipt</h2>
    <p>For a previously reviewed operation in these exact two years, check its recorded outcome without sending or repeating a copy request.</p>
    <form action={check} aria-label="Check known exact term plan receipt">
      <fieldset disabled={!hydrated||busy}>
        <label>Operation ID<input name="operationId" autoComplete="off" maxLength={36} required/></label>
        <label>Reviewed school day<input name="reviewedSchoolDay" type="date" required/></label>
        <label>Reviewed school timezone<input name="reviewedTimezone" maxLength={100} required autoComplete="off"/></label>
        <label>Review fingerprint<input name="expectedFingerprint" autoComplete="off" maxLength={64} required/></label>
        <p><button type="submit" className="button secondary" disabled={!hydrated||busy}>{busy?'Checking…':'Check exact receipt (read-only)'}</button></p>
      </fieldset>
    </form>
    {!busy&&<Outcome result={result}/>}
  </section>;
}

export function EnterExplicitTermDates({scope,options}:{scope:CatalogueCopyScope;options:TermOptions}){
  const hydrated=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [result,review,busy]=useActionState<TermPlanReviewResult,FormData>((_prior,data)=>reviewTermPlan(scope,data),{kind:'idle'});
  if(result.kind==='reviewed')return <ConfirmTermCatalogue key={result.review.operationId} scope={scope} review={result.review} ticket={result.ticket}/>;
  return <section className="panel" aria-label="Enter explicit target term dates">
    <h2>Enter target dates for every exact source term</h2>
    <p>{options.source.label} → {options.target.label}. Target dates must fall between {options.target.startsOn} and {options.target.endsOn} without overlap. Gaps are allowed.</p>
    <p>Source dates are references only. Every target start and end field is blank until you provide it. Nothing is inferred or saved by review.</p>
    <form action={review} aria-label="Review explicit target term dates">
      <fieldset disabled={!hydrated||busy}>
        {options.terms.map(t=><fieldset key={t.id}>
          <legend>{t.label}</legend><p>Recorded source dates: {t.startsOn} to {t.endsOn}</p>
          <label>Target start <input type="date" name={'start-'+t.id} min={options.target.startsOn} max={options.target.endsOn} required/></label>
          <label>Target end <input type="date" name={'end-'+t.id} min={options.target.startsOn} max={options.target.endsOn} required/></label>
        </fieldset>)}
        <button type="submit" className="button primary" disabled={!hydrated||busy}>{busy?'Reviewing exact plan…':'Review explicit dates (no save)'}</button>
      </fieldset>
    </form>
    {result.kind==='invalid'&&<p role="alert">Provide one complete nonoverlapping date range per source term within the target year.</p>}
    {result.kind==='unavailable'&&<p role="status">A current exact term plan could not be verified. Reload to review the current source. No plan was recorded.</p>}
  </section>;
}
