import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {key,sessionToken} from '../../../../../lib/auth';
import {openStockRegister} from '../../../../../lib/stock-register-ticket';
import {stockRegisterUrl} from '../../../../../lib/stock-register-contracts';
import {currentStockSummaryReader,readRecordedStockSummary} from '../../../../../lib/recorded-stock-summary-api';
import {stockSummaryScope,stockSummaryQuery,stockSummaryWindow,type RecordedStockSummary} from '../../../../../lib/recorded-stock-summary-contracts';
import {HomeworkFrame} from '../../homework/frame';
export const metadata:Metadata={title:'Recorded historical stock movements',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
function Counts({value}:{value:RecordedStockSummary}){
 if(!value.days.length)return <p role="status">No recorded movements were returned for these dates. This does not establish physical stock or activity.</p>;
 return <><p>Recorded unit: {value.unitLabel}</p><div className="table-scroll academic-table" role="region" aria-label="Recorded historical movements" tabIndex={0}>
 <table><thead><tr><th scope="col">School-local date</th><th scope="col">Receipt records</th><th scope="col">Received quantity</th>
 <th scope="col">Use records</th><th scope="col">Used quantity</th></tr></thead><tbody>
 {value.days.map(row=><tr key={row.day}><th scope="row"><time dateTime={row.day}>{row.day}</time></th>
 <td>{String(row.receiptCount)}</td><td>{String(row.receivedQuantity)} {value.unitLabel}</td>
 <td>{String(row.usedCount)}</td><td>{String(row.usedQuantity)} {value.unitLabel}</td></tr>)}</tbody></table></div></>;
}
export default async function RecordedStockSummaryPage({params,searchParams}:{params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const {schoolId}=await params,query=stockSummaryQuery.safeParse(await searchParams);if(!query.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const view=await openStockRegister(key(),query.data.selection,token,schoolId);
 if(view?.kind!=='ledger')notFound();
 const scope=stockSummaryScope.safeParse({schoolId,itemId:view.item});if(!scope.success)notFound();
 const school=await currentStockSummaryReader(token,scope.data).catch(()=>null);
 if(!school||await sessionToken()!==token)notFound();
 const {from,to}=query.data,attempted=from!==undefined||to!==undefined,window=stockSummaryWindow.safeParse({from,to});
 let result:RecordedStockSummary|null=null,failed=false;
 if(attempted&&window.success){
  try{result=await readRecordedStockSummary(token,scope.data,window.data);}catch(error){
   if(error instanceof ApiError&&error.status===401)redirect('/workspace');
   if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
   failed=true;
  }
  if(await sessionToken()!==token||!await currentStockSummaryReader(token,scope.data).catch(()=>null)||await sessionToken()!==token)notFound();
 }
 const base=stockRegisterUrl(school.id);
 return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Recorded historical stock movements">
 <p><a href={stockRegisterUrl(school.id,query.data.selection)}>Back to exact item movement history</a></p>
 <p>Only recorded receipts and uses for the selected item are counted by stored school-local date. This is not a current stock balance, valuation or net movement calculation. Dates without recorded movements are omitted; they do not establish physical activity.</p>
 <form method="get" action={base+'/movement-summary'} className="panel" aria-label="Choose historical school-local movement dates">
 <input type="hidden" name="selection" value={query.data.selection}/>
 <p>Choose up to 31 inclusive dates strictly before today in the school's timezone. The server verifies the school-local day.</p>
 <label>From <input name="from" type="date" required defaultValue={window.data?.from}/></label>
 <label>To <input name="to" type="date" required defaultValue={window.data?.to}/></label>
 <button type="submit" className="button primary">View recorded movements</button></form>
 {attempted&&!window.success&&<p role="alert">Choose one valid historical range of up to 31 dates. No summary was requested.</p>}
 {failed&&<p role="status">The exact historical range could not be verified. Check the dates and try again. No movements are shown.</p>}
 {result&&<Counts value={result}/>}
 </HomeworkFrame>;
}
