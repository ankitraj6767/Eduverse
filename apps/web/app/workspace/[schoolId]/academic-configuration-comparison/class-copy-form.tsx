'use client';
import {useActionState,useRef} from 'react';
import {confirmClassCatalogue,checkClassCatalogueTicket,checkKnownClassCatalogue} from './class-copy-actions';
import type {CatalogueCopyResult,CatalogueCopyReview,CatalogueCopyScope} from '../../../../lib/academic-class-catalogue-copy-contracts';

function Outcome({result}:{result:CatalogueCopyResult}){
  if(result.kind==='idle')return null;
  if(result.kind==='recorded')return <section aria-label="Verified recorded class catalogue copy">
    <h3>Class catalogue copy recorded</h3><p role="status">{result.receipt.recordedClasses.length} exact generated classes and their historical receipt were verified.</p>
    <p>This is the recorded original copy, not proof of the target catalogue's current completeness. No learner placement, term dates, subjects, staffing or timetable was copied.</p>
    <ul>{result.receipt.recordedClasses.map(row=><li key={row.generatedClassId}>{row.label} · {row.section}</li>)}</ul>
    <p>Operation: <bdi>{result.receipt.operationId}</bdi></p>
  </section>;
  const message=result.kind==='invalid'?'Provide the exact confirmation or receipt references.':
    result.kind==='unavailable'?'A current review or required authority could not be verified. No copy is confirmed.':
      'The recorded copy could not be verified. This does not establish whether an interrupted request saved.';
  return <p role="status">{message}</p>;
}
export function ConfirmClassCatalogue({scope,review,ticket}:{scope:CatalogueCopyScope;review:CatalogueCopyReview;ticket:string}){
  const attempted=useRef(false);
  const [result,submit,busy]=useActionState<CatalogueCopyResult,FormData>(async(_prior,data)=>{
    if(attempted.current)return {kind:'uncertain'};
    if(data.getAll('confirmed').length!==1||data.get('confirmed')!=='yes')return {kind:'invalid'};
    attempted.current=true;
    return confirmClassCatalogue(scope,ticket,data);
  },{kind:'idle'});
  const [observed,check,checking]=useActionState<CatalogueCopyResult,FormData>(()=>checkClassCatalogueTicket(scope,ticket),{kind:'idle'});
  const terminal=result.kind!=='idle'&&result.kind!=='invalid';
  return <section className="panel" aria-labelledby="class-catalogue-copy-review">
    <h2 id="class-catalogue-copy-review">Review exact next-year class catalogue generation</h2>
    <p>Source: {review.source.label}. Target: {review.target.label}.</p>
    <p>The server reviewed an empty, configured future next-year class catalogue. This is not a student rollover, a reservation or independent approval.</p>
    <p>Only the following complete class labels and sections will be generated with fresh IDs. Subjects, terms and dates, learners, staff and other records stay unchanged.</p>
    <div className="table-scroll academic-table" role="region" aria-label="Exact reviewed source classes" tabIndex={0}>
      <table><thead><tr><th scope="col">Class label</th><th scope="col">Section</th></tr></thead>
        <tbody>{review.classes.map(row=><tr key={row.id}><td>{row.label}</td><td>{row.section}</td></tr>)}</tbody></table>
    </div>
    <details><summary>Exact operation references for receipt recovery</summary>
      <dl><dt>Operation ID</dt><dd><bdi>{review.operationId}</bdi></dd>
        <dt>Reviewed school day</dt><dd>{review.reviewedSchoolDay}</dd>
        <dt>Review fingerprint</dt><dd style={{overflowWrap:'anywhere'}}>{review.expectedFingerprint}</dd></dl>
      <p>Keep these exact references for a read-only receipt check if the connection is interrupted.</p>
    </details>
    {!terminal&&<form action={submit} aria-label="Confirm exact class catalogue generation">
      <fieldset disabled={busy}>
        <label><input name="confirmed" value="yes" type="checkbox" required/> Confirm generating these exact classes in the selected empty target year</label>
        <p><button type="submit" className="button primary">{busy?'Checking and generating…':'Generate reviewed class catalogue'}</button></p>
      </fieldset>
    </form>}
    {!busy&&<Outcome result={result}/>}
    {terminal&&result.kind!=='recorded'&&!busy&&<form action={check} aria-label="Check historical class catalogue receipt">
      <p>No copy request will be resent. Only the exact recorded receipt will be checked.</p>
      <button type="submit" className="button secondary" disabled={checking}>{checking?'Checking…':'Check recorded receipt (read-only)'}</button>
    </form>}
    {!checking&&<Outcome result={observed}/>}
  </section>;
}
export function KnownClassCatalogueReceipt({scope}:{scope:CatalogueCopyScope}){
  const [result,check,busy]=useActionState<CatalogueCopyResult,FormData>((_prior,data)=>checkKnownClassCatalogue(scope,data),{kind:'idle'});
  return <section className="panel" aria-labelledby="known-catalogue-receipt">
    <h2 id="known-catalogue-receipt">Check an exact earlier class catalogue receipt</h2>
    <p>For a previously reviewed operation in these exact two years, check its recorded outcome without sending or repeating a copy request.</p>
    <form action={check} aria-label="Check known exact class catalogue receipt">
      <fieldset disabled={busy}>
        <label>Operation ID<input name="operationId" autoComplete="off" maxLength={36} required/></label>
        <label>Reviewed school day<input name="reviewedSchoolDay" type="date" required/></label>
        <label>Review fingerprint<input name="expectedFingerprint" autoComplete="off" maxLength={64} required/></label>
        <p><button type="submit" className="button secondary">{busy?'Checking…':'Check exact receipt (read-only)'}</button></p>
      </fieldset>
    </form>
    {!busy&&<Outcome result={result}/>}
  </section>;
}
