import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {sessionToken} from '../../../../../lib/auth';
import {currentReceiptCohortReader,readReceiptCohort} from '../../../../../lib/recorded-fee-receipt-summary-api';
import {receiptCohortScope,receiptCohortWindow,receiptCohortPagePath,receiptCohortTotals,exactReceiptAmount,type ReceiptCohortResult} from '../../../../../lib/recorded-fee-receipt-summary-contracts';
import {RetainedReportGuard} from '../../my-report-cards/print-controls';
export const metadata:Metadata={title:'Recorded fee receipt date cohorts',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
function ReceiptRows({value}:{value:ReceiptCohortResult}){
 const amount=(minor:string|bigint)=>value.currency+' '+exactReceiptAmount(String(minor),value.currencyMinorDigits);
 const totals=receiptCohortTotals(value);
 return <section className="panel" aria-labelledby="receipt-cohort-result">
 <h2 id="receipt-cohort-result">Current recorded totals for the selected received-on dates</h2>
 <p>Observation school-local date: <time dateTime={value.schoolToday}>{value.schoolToday}</time> · {value.timezone}. Currency {value.currency}; {value.currencyMinorDigits} minor digits.</p>
 {value.days.length?<div className="table-scroll" role="region" aria-label="Recorded receipts and current correction status" tabIndex={0}>
 <table><thead><tr><th scope="col">Received-on date</th><th scope="col">Gross recorded entries</th><th scope="col">Gross recorded amount</th>
 <th scope="col">Currently reversed entries</th><th scope="col">Currently reversed amount</th><th scope="col">Currently active entries</th><th scope="col">Currently active amount</th></tr></thead>
 <tbody>{value.days.map(row=><tr key={row.receivedOn}><th scope="row"><time dateTime={row.receivedOn}>{row.receivedOn}</time></th>
 <td>{row.grossCount}</td><td>{amount(row.grossMinor)}</td><td>{row.currentlyReversedCount}</td><td>{amount(row.currentlyReversedMinor)}</td><td>{row.currentlyActiveCount}</td><td>{amount(row.currentlyActiveMinor)}</td></tr>)}</tbody>
 <tfoot><tr><th scope="row">Total of returned cohort</th><td>{totals.grossCount}</td><td>{amount(totals.grossMinor)}</td><td>{totals.currentlyReversedCount}</td><td>{amount(totals.currentlyReversedMinor)}</td><td>{totals.currentlyActiveCount}</td><td>{amount(totals.currentlyActiveMinor)}</td></tr></tfoot>
 </table></div>:<p role="status">No recorded receipt entries were returned for this exact currency and date range. This does not establish that no money was received.</p>}
 </section>;
}
export default async function ReceiptCohortPage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const scope=receiptCohortScope.safeParse((await params).schoolId);if(!scope.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const school=await currentReceiptCohortReader(token,scope.data).catch(()=>null);
 if(!school||await sessionToken()!==token)notFound();
 const query=await searchParams,requested=Object.keys(query).length>0,window=receiptCohortWindow.safeParse(query);
 let value:ReceiptCohortResult|null=null,failed=false;
 if(window.success){
  try{value=await readReceiptCohort(token,scope.data,window.data);}catch(error){
   if(error instanceof ApiError&&error.status===401)redirect('/workspace');
   if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
   failed=true;
  }
  if(await sessionToken()!==token||!await currentReceiptCohortReader(token,scope.data).catch(()=>null)||await sessionToken()!==token)notFound();
 }
 return <div className="page-shell"><RetainedReportGuard/><main id="content" className="workspace-main">
 <nav className="breadcrumb" aria-label="Breadcrumb"><a href={'/workspace/'+scope.data+'/fees'}>Back to fee plans</a></nav>
 <h1>Recorded fee receipt date cohorts</h1>
 <p>Only recorded offline receipt entries of issued invoices for one currency. Reversal and active amounts describe their current recorded correction status, not their state as of the selected date. Later recorded receipts and corrections may change the observation.</p>
 <p>This is not income, cash or bank balance, historical outstanding, actual payment, settlement, refund or provider reconciliation. Missing dates are omitted, not inferred as zero.</p>
 <form method="get" action={receiptCohortPagePath(scope.data)} className="panel" aria-label="Choose exact currency and past received-on dates">
 <p>Choose one supported currency code and up to 31 inclusive dates strictly before school today.</p>
 <label>Currency code <input name="currency" required minLength={3} maxLength={3} pattern="[A-Z]{3}" autoComplete="off" spellCheck={false} defaultValue={window.data?.currency}/></label>
 <label>From <input type="date" name="from" required min="1900-01-01" defaultValue={window.data?.from}/></label>
 <label>To <input type="date" name="to" required min="1900-01-01" defaultValue={window.data?.to}/></label>
 <button type="submit" className="button primary">Check recorded receipt cohort</button>
 </form>
 {requested&&!window.success&&<p role="alert">Choose an exact currency and valid range up to 31 dates. No report was requested.</p>}
 {failed&&<p role="status">The complete exact receipt cohort could not be verified. Check the dates and currency. No totals or partial results are shown.</p>}
 {value&&<ReceiptRows value={value}/>}
 </main></div>;
}
