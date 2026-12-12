import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {admissionPlacementReturnPath} from '../../../../../../lib/academic-placement-entry';
import {ApiError} from '../../../../../../lib/api';
import {key} from '../../../../../../lib/auth';
import {
  admissionInvoiceOptions,admissionInvoiceReviewPath,canReviewAdmissionInvoices,currentAdmissionInvoiceEnrollment,
  invoiceReviewQuery,matchingAdmissionInvoiceIntegrity,openAdmissionInvoiceReview,reviewedAdmissionInvoice,sealAdmissionInvoiceReview,
} from '../../../../../../lib/admission-invoice-review';
import {schoolIdSchema} from '../../../../../../lib/contracts';
import {showMinorAmount} from '../../../../../../lib/fee-plan-contracts';
import {INTEGRITY_DISCREPANCY_LABELS, INTEGRITY_STATUS_LABELS,invoiceIntegrityPath} from '../../../../../../lib/invoice-integrity-contracts';
import {formatInvoiceIntegrityAmount} from '../../../../../../lib/invoice-integrity-money';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';
import {onAdmissionError,schoolForAdmissions} from '../../access';

export const metadata:Metadata={title:'Admission invoice review',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function RecordedTime({instant}:{instant:string}){
  // Preserve the exact precision and the returned UTC offset; do not apply a device timezone.
  const text=instant.replace('T',' ').replace(/(?:Z|[+-][0-9]{2}:[0-9]{2})$/,offset=>offset==='Z'?' UTC':' '+offset);
  return <time dateTime={instant}>{text}</time>;
}

function recover(cause:unknown){
  // These statuses represent fresh access or exact-record loss and should hide
  // the whole private projection, even when an earlier read succeeded.
  if(cause instanceof ApiError&&[401,403,404].includes(cause.status))onAdmissionError(cause);
  return null;
}
export default async function AdmissionInvoiceReview({params,searchParams}:{
  params:Promise<{schoolId:string;caseId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const route=await params,caseId=schoolIdSchema.safeParse(route.caseId);
  const query=invoiceReviewQuery.safeParse(await searchParams);
  if(!caseId.success||!query.success)notFound();
  const {token,school}=await schoolForAdmissions(route.schoolId);
  if(!canReviewAdmissionInvoices(school.permissions))notFound();
  const scope=await openAdmissionInvoiceReview(key(),token,school.id,caseId.data,query.data.selection);
  if(!scope)notFound();
  const path=(ticket:string,invoice?:string)=>admissionInvoiceReviewPath(school.id,caseId.data,ticket,invoice);
  const back=admissionPlacementReturnPath(school.id,scope.caseReturn),here=path(query.data.selection,query.data.invoice);
  const verified=await currentAdmissionInvoiceEnrollment(token,scope).then(row=>({row})).catch(recover);
  if(verified&&!verified.row)notFound();
  let options:Awaited<ReturnType<typeof admissionInvoiceOptions>>|null=null;
  let detail:Awaited<ReturnType<typeof reviewedAdmissionInvoice>>|null=null;
  let integrity:Awaited<ReturnType<typeof matchingAdmissionInvoiceIntegrity>>|null=null;
  if(verified?.row){
    if(!query.data.invoice){
      options=await admissionInvoiceOptions(token,scope).catch(recover);
    }else{
      const checked=await reviewedAdmissionInvoice(token,scope,query.data.invoice).then(row=>({row})).catch(recover);
      if(checked&&!checked.row)notFound();
      detail=checked?.row??null;
      if(detail)integrity=await matchingAdmissionInvoiceIntegrity(token,school.id,detail.invoice,detail.totalMinor).catch(recover);
    }
  }
  const next=options?.next?path(await sealAdmissionInvoiceReview(key(),token,{...scope,after:options.next})):null;
  const first=scope.after&&options?path(await sealAdmissionInvoiceReview(key(),token,{...scope,after:undefined})):null;
  const incomplete=!verified||(query.data.invoice?!detail:!options);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private admission and fees staff" title="Admission invoice review">
    <RevalidatePrivatePage/>
    <p><a className="button secondary" href={back}>Back to this admission case</a></p>
    {incomplete?<section className="panel">
      <p role="alert">The exact enrollment or invoice information could not be checked. No invoice amounts are shown.</p>
      <a className="button secondary" href={here}>Check this selection again</a>
    </section>:<>
      <p>Review issued invoices belonging to this enrolled student. This does not establish when or why an invoice was created, which academic year it covers, or whether payment settled.</p>
      {verified?.row&&<p><strong>Enrollment recorded:</strong> <RecordedTime instant={verified.row.enrolledAt}/></p>}
      {options&&<section className="panel" aria-labelledby="admission-invoice-options">
        <h2 id="admission-invoice-options">Issued invoices on this directory page</h2>
        <p>School invoice pages are checked one at a time. A page without matches does not mean there are no invoices for the student.</p>
        {options.rows.length?<ul>{options.rows.map(row=><li key={row.id}>
          <a href={path(query.data.selection,row.id)}>Review issued invoice {row.reference}</a>
          {row.issuedAt&&<> · Issued at <RecordedTime instant={row.issuedAt}/></>}
        </li>)}</ul>:<p>No matching issued invoice on this page.</p>}
        {(first||next)&&<nav aria-label="Invoice directory pages" className="workspace-tools">
          {first&&<a href={first}>First directory page</a>}
          {next&&<a href={next}>Next directory page</a>}
        </nav>}
      </section>}
      {detail&&<>
        <section className="panel" aria-labelledby="admission-invoice-exact">
          <h2 id="admission-invoice-exact">Issued invoice {detail.invoice.reference}</h2>
          <p>This exact issued invoice belongs to the student enrolled on this case.</p>
          {detail.invoice.issuedAt&&<p><strong>Issued at:</strong> <RecordedTime instant={detail.invoice.issuedAt}/></p>}
          <p><strong>Issued invoice total:</strong> {showMinorAmount(detail.totalMinor,detail.invoice.currencyMinorDigits,detail.invoice.currency)}</p>
          <nav aria-label="Exact invoice links" className="workspace-tools">
            <a href={path(query.data.selection)}>Back to this invoice directory page</a>
            <a href={'/workspace/'+school.id+'/fees/invoices/'+detail.invoice.id}>Open exact issued invoice</a>
            <a href={'/workspace/'+school.id+'/fees/'+detail.invoice.planId}>Open source fee plan</a>
          </nav>
        </section>
        <section className="panel" aria-labelledby="admission-offline-ledger">
          <h2 id="admission-offline-ledger">Independent offline ledger check</h2>
          <p>The school’s recorded amounts are not a verified guardian payment, bank or payment-provider settlement, or a refund. This review changes no records.</p>
          {integrity?<>
            <p><strong>Offline ledger status:</strong> {INTEGRITY_STATUS_LABELS[integrity.status]}</p>
            <p>Amounts checked as of school date <time dateTime={integrity.schoolToday}>{integrity.schoolToday}</time>.</p>
            {integrity.discrepancies.length>0?<><p>No ledger amounts are shown here until these records can be reconciled.</p>
              <ul>{integrity.discrepancies.map(flag=><li key={flag}>{INTEGRITY_DISCREPANCY_LABELS[flag]}</li>)}</ul></>:<dl className="summary-grid">
              <div><dt>Active recorded amount</dt><dd>{formatInvoiceIntegrityAmount(integrity.activeRecordedMinor,detail.invoice.currencyMinorDigits,detail.invoice.currency)??'Unavailable'}</dd></div>
              <div><dt>Reversed recorded amount</dt><dd>{formatInvoiceIntegrityAmount(integrity.reversedMinor,detail.invoice.currencyMinorDigits,detail.invoice.currency)??'Unavailable'}</dd></div>
              <div><dt>Amount not recorded against this invoice</dt><dd>{integrity.remainingMinor===null?'Unavailable':formatInvoiceIntegrityAmount(integrity.remainingMinor,detail.invoice.currencyMinorDigits,detail.invoice.currency)??'Unavailable'}</dd></div>
            </dl>}
            <a href={invoiceIntegrityPath(school.id,detail.invoice.id)}>Open complete offline ledger check</a>
          </>:<><p role="alert">The offline ledger comparison could not be verified. No ledger totals or payment status are shown.</p>
            <a href={here}>Retry this invoice review</a></>}
        </section>
      </>}
    </>}
  </HomeworkFrame>;
}
