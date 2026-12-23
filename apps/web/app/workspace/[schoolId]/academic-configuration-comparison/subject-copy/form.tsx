'use client';
import {useActionState,useRef,useSyncExternalStore} from 'react';
import {confirmSubjectCatalogue,checkSubjectCatalogueTicket,checkKnownSubjectCatalogue} from './actions';
import type {CatalogueCopyResult,CatalogueCopyReview,CatalogueCopyScope} from '../../../../../lib/academic-subject-catalogue-copy-contracts';

const subscribe=()=>()=>{};
const clientReady=()=>true;
const serverReady=()=>false;
function Outcome({result}:{result:CatalogueCopyResult}){
  if(result.kind==='idle')return null;
  if(result.kind==='recorded')return <section aria-label="Verified recorded subject catalogue copy">
    <h3>Subject catalogue copy recorded</h3><p role="status">{result.receipt.recordedSubjects.length} exact generated subjects and their historical receipt were verified.</p>
    <p>This is the recorded original copy, not proof of the target catalogue's current completeness. No learner placement, term dates, classes, subject groups, staffing or timetable was copied.</p>
    <ul>{result.receipt.recordedSubjects.map(row=><li key={row.generatedSubjectId}>{row.code} · {row.label}</li>)}</ul>
    <p>Operation: <bdi>{result.receipt.operationId}</bdi></p>
  </section>;
  const message=result.kind==='invalid'?'Provide the exact confirmation or receipt references.':
    result.kind==='unavailable'?'A current review or required authority could not be verified. No copy is confirmed.':
      'The recorded copy could not be verified. This does not establish whether an interrupted request saved.';
  return <p role="status">{message}</p>;
}
export function ConfirmSubjectCatalogue({scope,review,ticket}:{scope:CatalogueCopyScope;review:CatalogueCopyReview;ticket:string}){
  const hydrated=useSyncExternalStore(subscribe,clientReady,serverReady);
  const attempted=useRef(false);
  const [result,submit,busy]=useActionState<CatalogueCopyResult,FormData>(async(_prior,data)=>{
    if(attempted.current)return {kind:'uncertain'};
    if(data.getAll('confirmed').length!==1||data.get('confirmed')!=='yes')return {kind:'invalid'};
    attempted.current=true;
    return confirmSubjectCatalogue(scope,ticket,data);
  },{kind:'idle'});
  const [observed,check,checking]=useActionState<CatalogueCopyResult,FormData>(()=>checkSubjectCatalogueTicket(scope,ticket),{kind:'idle'});
  const terminal=result.kind!=='idle'&&result.kind!=='invalid';
  return <section className="panel" aria-labelledby="subject-catalogue-copy-review">
    <h2 id="subject-catalogue-copy-review">Review exact next-year subject catalogue generation</h2>
    <p>Source: {review.source.label}. Target: {review.target.label}.</p>
    <p>The server reviewed an empty, configured future next-year subject catalogue. This is not a student rollover, a reservation or independent approval.</p>
    <p>Only the following complete subject codes and labels will be generated with fresh IDs. Classes, subject groups and assignments, terms and dates, learners, staff and other records stay unchanged.</p>
    <div className="table-scroll academic-table" role="region" aria-label="Exact reviewed source subjects" tabIndex={0}>
      <table><thead><tr><th scope="col">Subject code</th><th scope="col">Label</th></tr></thead>
        <tbody>{review.subjects.map(row=><tr key={row.id}><td>{row.code}</td><td>{row.label}</td></tr>)}</tbody></table>
    </div>
    <details><summary>Exact operation references for receipt recovery</summary>
      <dl><dt>Operation ID</dt><dd><bdi>{review.operationId}</bdi></dd>
        <dt>Reviewed school day</dt><dd>{review.reviewedSchoolDay}</dd>
        <dt>Review fingerprint</dt><dd style={{overflowWrap:'anywhere'}}>{review.expectedFingerprint}</dd></dl>
      <p>Keep these exact references for a read-only receipt check if the connection is interrupted.</p>
    </details>
    {!terminal&&<form action={submit} aria-label="Confirm exact subject catalogue generation">
      <fieldset disabled={!hydrated||busy}>
        <label><input name="confirmed" value="yes" type="checkbox" required/> Confirm generating these exact subjects in the selected empty target year</label>
        <p><button type="submit" className="button primary" disabled={!hydrated||busy}>{busy?'Checking and generating…':'Generate reviewed subject catalogue'}</button></p>
      </fieldset>
    </form>}
    {!busy&&<Outcome result={result}/>}
    {terminal&&result.kind!=='recorded'&&!busy&&<form action={check} aria-label="Check historical subject catalogue receipt">
      <p>No copy request will be resent. Only the exact recorded receipt will be checked.</p>
      <button type="submit" className="button secondary" disabled={!hydrated||checking}>{checking?'Checking…':'Check recorded receipt (read-only)'}</button>
    </form>}
    {!checking&&<Outcome result={observed}/>}
  </section>;
}
export function KnownSubjectCatalogueReceipt({scope}:{scope:CatalogueCopyScope}){
  const hydrated=useSyncExternalStore(subscribe,clientReady,serverReady);
  const [result,check,busy]=useActionState<CatalogueCopyResult,FormData>((_prior,data)=>checkKnownSubjectCatalogue(scope,data),{kind:'idle'});
  return <section className="panel" aria-labelledby="known-catalogue-receipt">
    <h2 id="known-catalogue-receipt">Check an exact earlier subject catalogue receipt</h2>
    <p>For a previously reviewed operation in these exact two years, check its recorded outcome without sending or repeating a copy request.</p>
    <form action={check} aria-label="Check known exact subject catalogue receipt">
      <fieldset disabled={!hydrated||busy}>
        <label>Operation ID<input name="operationId" autoComplete="off" maxLength={36} required/></label>
        <label>Reviewed school day<input name="reviewedSchoolDay" type="date" required/></label>
        <label>Review fingerprint<input name="expectedFingerprint" autoComplete="off" maxLength={64} required/></label>
        <p><button type="submit" className="button secondary" disabled={!hydrated||busy}>{busy?'Checking…':'Check exact receipt (read-only)'}</button></p>
      </fieldset>
    </form>
    {!busy&&<Outcome result={result}/>}
  </section>;
}
