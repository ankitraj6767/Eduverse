import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../../lib/api';
import {readInvoiceIntegrity} from '../../../../../../../lib/invoice-integrity-api';
import {INTEGRITY_DISCREPANCY_LABELS,INTEGRITY_STATUS_LABELS,invoiceIntegrityNavigation,invoiceIntegrityScope,type InvoiceIntegrityView}
  from '../../../../../../../lib/invoice-integrity-contracts';
import {formatInvoiceIntegrityAmount} from '../../../../../../../lib/invoice-integrity-money';
import {FeeFrame} from '../../../frame';
import {invoiceAccess} from '../../access';

export const metadata:Metadata={title:'Issued-invoice ledger integrity',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function Amount({minor,currency,digits}:{minor:string|null;currency:string;digits:number|null}){
  if(minor===null)return <>Unavailable</>;
  if(digits===null)return <>{currency} {minor} minor units <span className="hint">(currency precision unavailable)</span></>;
  return <>{formatInvoiceIntegrityAmount(minor,digits,currency)??'Unavailable'}</>;
}
function AmountRow({label,minor,view}:{label:string;minor:string|null;view:InvoiceIntegrityView}){
  return <div><dt>{label}</dt><dd><Amount minor={minor} currency={view.currency} digits={view.currencyMinorDigits}/></dd></div>;
}
export default async function StaffInvoiceIntegrity({params,searchParams}:{
  params:Promise<{schoolId:string;invoiceId:string}>;
  searchParams?:Promise<{ledgerAfter?:string|string[]}>;
}){
  const parsed=invoiceIntegrityScope.safeParse(await params);
  if(!parsed.success)notFound();
  const {school,token}=await invoiceAccess(parsed.data.schoolId);
  const {invoiceId}=parsed.data;
  const navigation=invoiceIntegrityNavigation(school.id,invoiceId,(await searchParams)?.ledgerAfter);
  let view:InvoiceIntegrityView|null=null;
  try{
    // This exact report rechecks tenant, fees.read and authoritative issued status.
    // It does not load the staff invoice object, student record or receipt list.
    view=await readInvoiceIntegrity(token,{schoolId:school.id,invoiceId});
  }catch(cause){
    if(cause instanceof ApiError&&cause.status===401)redirect('/workspace');
    if(cause instanceof ApiError&&(cause.status===403||cause.status===404))notFound();
  }
  const incompleteLines=view?.discrepancies.some(flag=>flag==='MISSING_ISSUED_LINES'||flag==='INVALID_LINE_SEQUENCE');
  return <FeeFrame schoolName={school.displayName} schoolId={school.id} title="Issued-invoice ledger integrity" detail>
    <nav className="workspace-tools" aria-label="Invoice integrity navigation">
      <a className="button secondary" href={navigation.invoice}>Back to this invoice</a>
      {navigation.ledger&&<a className="button secondary" href={navigation.ledger}>Back to the recorded payments page</a>}
      <a className="button secondary" href={navigation.integrity}>Refresh integrity check</a>
    </nav>
    <p className="lead">Read-only comparison of the issued invoice and amounts entered in the offline ledger. It does not verify bank or payment-provider settlement.</p>
    {view?<>
      <section className="panel" aria-labelledby="integrity-amounts">
        <h2 id="integrity-amounts">Ledger amounts</h2>
        <p>School date: <time dateTime={view.schoolToday}>{view.schoolToday}</time> · <strong>{INTEGRITY_STATUS_LABELS[view.status]}</strong></p>
        <dl className="summary-grid">
          <AmountRow label="Issued invoice amount" minor={incompleteLines?null:view.invoiceMinor} view={view}/>
          <AmountRow label="Scheduled through the school date" minor={view.scheduledThroughTodayMinor} view={view}/>
          <AmountRow label="All recorded amounts" minor={view.grossRecordedMinor} view={view}/>
          <AmountRow label="Reversed in the ledger" minor={view.reversedMinor} view={view}/>
          <AmountRow label="Active recorded amount" minor={view.activeRecordedMinor} view={view}/>
          <AmountRow label="Amount not recorded against this invoice" minor={view.remainingMinor} view={view}/>
        </dl>
        <p className="hint">Scheduled amounts are based on issued line dates, not overdue amounts or the allocation of a ledger entry.</p>
        {view.status==='UNRECORDED'&&<p>No active amount is recorded against this invoice. Reversed entries can still exist.</p>}
      </section>
      <section className="panel" aria-labelledby="integrity-findings">
        <h2 id="integrity-findings">Integrity findings</h2>
        {view.discrepancies.length>0?<><p>Review the flagged records before relying on a remaining amount.</p>
          <ul>{view.discrepancies.map(flag=><li key={flag}>{INTEGRITY_DISCREPANCY_LABELS[flag]}</li>)}</ul></>:
          <p>No discrepancy was found by this comparison.</p>}
        <p className="hint">A ledger reversal is not a refund. This screen changes no records and moves no money.</p>
      </section>
    </>:<section className="panel" aria-labelledby="integrity-unavailable">
      <h2 id="integrity-unavailable">Integrity information unavailable</h2>
      <p role="alert">The exact integrity data could not be verified. No amounts are shown. Refresh to check again.</p>
    </section>}
  </FeeFrame>;
}
