import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {ApiError} from '../../../../lib/api';
import {CAMPUS_ACCESS_MANAGE,campusGrantQuery,campusGrantReceiptPath,knownCampusGrantReference,
  readCampusGrantReceipt} from '../../../../lib/campus-grant-receipt-api';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';

export const metadata:Metadata={title:'Check a campus grant receipt',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function CampusGrantReceiptPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(CAMPUS_ACCESS_MANAGE))notFound();
  const query=campusGrantQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const campus=knownCampusGrantReference.safeParse(query.data.campus);
  const grant=knownCampusGrantReference.safeParse(query.data.grant);
  const path=campusGrantReceiptPath(school.id);
  const invalid=(query.data.campus!==undefined&&!campus.success)||
    (query.data.grant!==undefined&&(!grant.success||!campus.success));
  const read=campus.success&&grant.success?await academicView(readCampusGrantReceipt(token,school.id,campus.data,grant.data)
    .then(receipt=>({kind:'verified' as const,receipt})).catch((error:unknown)=>{
      if(error instanceof ApiError&&error.status===401)throw error;
      if(error instanceof ApiError&&(error.status===403||error.status===404))return {kind:'unavailable' as const};
      return {kind:'unverified' as const};
    })):null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    caption="Private campus access administration" title="Check a campus grant receipt">
    <RevalidatePrivatePage />
    <section className="panel" aria-labelledby="campus-grant-receipt-heading">
      <h2 id="campus-grant-receipt-heading">Known grant reference</h2>
      <p id="campus-grant-receipt-guide">Enter the exact campus and grant references you already know. This check does not list grants, change access or reveal the assigned person.</p>
      <form action={path} method="get" aria-label="Check a known campus grant receipt">
        <p><label>Campus reference<input type="text" name="campus" required maxLength={64} autoComplete="off"
          spellCheck={false} aria-describedby="campus-grant-receipt-guide"
          defaultValue={campus.success?campus.data:undefined}/></label></p>
        <p><label>Grant reference<input type="text" name="grant" required maxLength={64} autoComplete="off"
          spellCheck={false} aria-describedby="campus-grant-receipt-guide"
          defaultValue={grant.success?grant.data:undefined}/></label></p>
        <p><button className="button secondary" type="submit">Check grant receipt</button></p>
      </form>
      {invalid&&<p role="alert">Enter both full references. No grant was checked.</p>}
      {read?.kind==='unavailable'&&<p role="alert">This campus grant receipt is not available to your account in this school.</p>}
      {read?.kind==='unverified'&&campus.success&&grant.success&&<>
        <p role="alert">The recorded campus grant could not be verified. No grant details are shown.</p>
        <p><a className="button secondary" href={campusGrantReceiptPath(school.id,campus.data,grant.data)}>Check this receipt again</a></p>
      </>}
    </section>
    {read?.kind==='verified'&&campus.success&&grant.success&&<section className="panel" aria-labelledby="campus-grant-recorded-result">
      <h2 id="campus-grant-recorded-result">Recorded campus grant receipt</h2>
      <dl>
        <div><dt>Grant reference</dt><dd>{read.receipt.id}</dd></div>
        <div><dt>Recorded state</dt><dd>{read.receipt.revoked?'Revoked':'Not revoked'}</dd></div>
      </dl>
      <p>This records revocation status only. It does not establish current effective campus access or identify the recipient.</p>
      <p><a className="button secondary" href={campusGrantReceiptPath(school.id,campus.data,grant.data)}>Check this receipt again</a></p>
    </section>}
  </HomeworkFrame>;
}
