import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../lib/api';
import {sessionToken} from '../../../../../../lib/auth';
import {currentSummaryAuthority,readRecordedSummary} from '../../../../../../lib/recorded-attendance-summary-api';
import {summaryScope,summaryWindow,summaryPagePath,summaryTotals,type RecordedSummary} from '../../../../../../lib/recorded-attendance-summary-contracts';
export const metadata:Metadata={title:'Recorded historical attendance summary',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const headings=['Recorded marks','Present','Absent','Late','Excused'];
function CountTable({value}:{value:RecordedSummary}){
 if(!value.days.length)return <p role="status">No recorded marks were returned for these dates. This does not establish absence or enrollment.</p>;
 const totals=summaryTotals(value);
 return <div className="table-scroll academic-table" role="region" aria-label="Recorded historical mark counts" tabIndex={0}>
 <table><thead><tr><th scope="col">School-local date</th>{headings.map(h=><th key={h} scope="col">{h}</th>)}</tr></thead>
 <tbody>{value.days.map(row=><tr key={row.day}><th scope="row"><time dateTime={row.day}>{row.day}</time></th>
 {[row.recordedCount,row.presentCount,row.absentCount,row.lateCount,row.excusedCount].map((n,i)=><td key={i}>{String(n)}</td>)}</tr>)}</tbody>
 <tfoot><tr><th scope="row">Total recorded marks</th>{Object.values(totals).map((n,i)=><td key={i}>{String(n)}</td>)}</tr></tfoot></table></div>;
}
export default async function RecordedAttendanceSummaryPage({params,searchParams}:{params:Promise<{schoolId:string;yearId:string;classId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const scope=summaryScope.safeParse(await params);if(!scope.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const query=await searchParams,requested=Object.keys(query).length>0,window=summaryWindow.safeParse(query);
 const authority=await currentSummaryAuthority(token,scope.data).catch(()=>null);
 if(!authority||await sessionToken()!==token)notFound();
 let result:RecordedSummary|null=null,failed=false;
 if(window.success){
  const bounds=authority.assignment;
  if(bounds&&(window.data.from<bounds.startsOn||window.data.to>bounds.endsOn))failed=true;
  else try{result=await readRecordedSummary(token,scope.data,window.data);}catch(error){
    if(error instanceof ApiError&&error.status===401)redirect('/workspace');
    if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
    failed=true;
  }
  if(await sessionToken()!==token)notFound();
  const current=await currentSummaryAuthority(token,scope.data).catch(()=>null);
  if(!current||await sessionToken()!==token)notFound();
  if(current.assignment&&(window.data.from<current.assignment.startsOn||window.data.to>current.assignment.endsOn)){result=null;failed=true;}
 }
 const base=summaryPagePath(scope.data);
 return <div className="page-shell"><main className="workspace-main" id="content">
 <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={'/workspace/'+scope.data.schoolId}>{authority.school.displayName}</Link>
 {authority.assignment&&<><span aria-hidden="true">/</span><Link href={'/workspace/'+scope.data.schoolId+'/my-classes?'+new URLSearchParams({year:scope.data.yearId,class:scope.data.classId})}>Assigned class</Link></>}</nav>
 <h1>Recorded historical attendance summary</h1>
 {authority.assignment&&<p>{authority.assignment.label} · {authority.assignment.section} · {authority.assignment.yearLabel}</p>}
 <p>Only current stored marks for the selected exact class are counted, including marks subsequently corrected. This is not a student roster or attendance rate. Dates without recorded marks are omitted; no missing mark, absence, eligibility or enrollment count is inferred.</p>
 <form method="get" action={base} className="panel" aria-label="Choose historical school-local date range">
 <p>Choose up to 31 inclusive dates strictly before today in the school's timezone and within the academic year. The server verifies the school-local day and exact year.</p>
 <label>From <input name="from" type="date" required min={authority.assignment?.startsOn} max={authority.assignment?.endsOn} defaultValue={window.data?.from}/></label>
 <label>To <input name="to" type="date" required min={authority.assignment?.startsOn} max={authority.assignment?.endsOn} defaultValue={window.data?.to}/></label>
 <button type="submit" className="button primary">View recorded counts</button></form>
 {requested&&!window.success&&<p role="alert">Choose one valid historical range of up to 31 dates. No summary was requested.</p>}
 {failed&&<p role="status">The exact historical range could not be verified. Check the dates and reload. No counts are shown.</p>}
 {result&&<CountTable value={result}/>}
 </main></div>;
}
