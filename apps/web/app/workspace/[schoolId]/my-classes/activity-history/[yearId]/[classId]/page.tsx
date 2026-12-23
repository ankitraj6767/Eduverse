import type {Metadata} from 'next';
import {RetainedReportGuard} from '../../../../my-report-cards/print-controls';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../../lib/api';
import {sessionToken} from '../../../../../../../lib/auth';
import {currentActivityHistoryAuthority,readActivityHistory} from '../../../../../../../lib/class-activity-history-api';
import {historyScope,historyWindow,historyPagePath,type RecordedActivityHistory} from '../../../../../../../lib/class-activity-history-contracts';
import {activityLabels,activityPath} from '../../../../../../../lib/class-activity-contracts';

export const metadata:Metadata={title:'Historical group activity log',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
function RecordedDays({value}:{value:RecordedActivityHistory}){
 return <>
 <p>School timezone: {value.timezone}</p>
 {value.days.length?<div className="table-scroll academic-table" role="region" aria-label="Recorded group activities by date" tabIndex={0}>
 <table><thead><tr><th scope="col">School-local date</th><th scope="col">Recorded group activity categories</th></tr></thead>
 <tbody>{value.days.map(row=><tr key={row.day}><th scope="row"><time dateTime={row.day}>{row.day}</time></th>
 <td><ul>{row.categories.map(category=><li key={category}>{activityLabels[category]}</li>)}</ul></td></tr>)}</tbody></table></div>:
 <p role="status">No group activity categories were returned for these dates. This is not evidence of absence or individual participation.</p>}
 </>;
}
export default async function ActivityHistoryPage({params,searchParams}:{params:Promise<{schoolId:string;yearId:string;classId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const scope=historyScope.safeParse(await params);if(!scope.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const query=await searchParams,requested=Object.keys(query).length>0,window=historyWindow.safeParse(query);
 let authority=await currentActivityHistoryAuthority(token,scope.data).catch(()=>null);
 if(!authority||await sessionToken()!==token)notFound();
 let result:RecordedActivityHistory|null=null,failed=false;
 if(window.success){
  if(window.data.from<authority.assignment.startsOn||window.data.to>authority.assignment.endsOn)failed=true;
  else try{result=await readActivityHistory(token,scope.data,window.data);}catch(error){
   if(error instanceof ApiError&&error.status===401)redirect('/workspace');
   if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
   failed=true;
  }
  if(await sessionToken()!==token)notFound();
  const current=await currentActivityHistoryAuthority(token,scope.data).catch(()=>null);
  if(!current||await sessionToken()!==token)notFound();
  if(current.assignment.startsOn!==authority.assignment.startsOn||current.assignment.endsOn!==authority.assignment.endsOn){result=null;failed=true;}
  authority=current;
 }
 return <div className="page-shell"><RetainedReportGuard/><main className="workspace-main" id="content">
 <nav className="breadcrumb" aria-label="Breadcrumb"><a href={activityPath(scope.data)}>Assigned class activity log</a></nav>
 <h1>Historical group activity log</h1>
 <p>{authority.assignment.label} · {authority.assignment.section} · {authority.assignment.yearLabel}</p>
 <p>Only recorded group activity categories are shown. Dates without records are omitted. This is not individual participation, attendance, enrollment, or assessment.</p>
 <form method="get" action={historyPagePath(scope.data)} className="panel" aria-label="Choose historical school-local date range">
 <p>Choose up to 31 inclusive dates strictly before today in the school's timezone and within the academic year. The server verifies current module access, assignment and the school-local day.</p>
 <label>From <input name="from" type="date" required min={authority.assignment.startsOn} max={authority.assignment.endsOn} defaultValue={window.data?.from}/></label>
 <label>To <input name="to" type="date" required min={authority.assignment.startsOn} max={authority.assignment.endsOn} defaultValue={window.data?.to}/></label>
 <button type="submit" className="button primary">View recorded group activities</button></form>
 {requested&&!window.success&&<p role="alert">Choose one valid historical range of up to 31 dates. No history was requested.</p>}
 {failed&&<p role="status">The exact historical range could not be verified. Check the dates and reload. No activity categories are shown.</p>}
 {result&&<RecordedDays value={result}/>}
 </main></div>;
}
