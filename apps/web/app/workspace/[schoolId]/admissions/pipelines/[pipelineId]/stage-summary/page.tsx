import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError} from '../../../../../../../lib/api';
import {sessionToken} from '../../../../../../../lib/auth';
import {currentStageSummaryReader,readStageSummary} from '../../../../../../../lib/recorded-admission-stage-summary-api';
import {stageSummaryScope,stageSummaryPipelinePath,type StageSummaryResult} from '../../../../../../../lib/recorded-admission-stage-summary-contracts';
import {RetainedReportGuard} from '../../../../my-report-cards/print-controls';
export const metadata:Metadata={title:'Recorded admission stage counts',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
const outcomes={OPEN:'Open',ADMITTED:'Admitted case',REJECTED:'Rejected',WITHDRAWN:'Withdrawn'};
function StageRows({value}:{value:StageSummaryResult}){
 return <section className="panel" aria-labelledby="recorded-stage-result">
  <h2 id="recorded-stage-result">Current recorded cases by configured stage</h2>
  <p>Total of complete recorded case counts: <strong>{value.recordedCaseCount}</strong></p>
  <div className="table-scroll" role="region" aria-label="Current admission stage counts" tabIndex={0}>
   <table><thead><tr><th scope="col">Configured stage</th><th scope="col">Case outcome</th><th scope="col">Recorded cases</th></tr></thead>
   <tbody>{value.stages.map(row=><tr key={row.stageKey}><th scope="row">{row.stageLabel}</th>
    <td>{outcomes[row.outcome]}</td><td>{row.recordedCaseCount}</td></tr>)}</tbody></table>
  </div><p>Zero means that no current recorded cases were found for that exact configured stage.</p>
 </section>;
}
export default async function StageSummaryPage({params,searchParams}:{params:Promise<{schoolId:string;pipelineId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
 const scope=stageSummaryScope.safeParse(await params);if(!scope.success||Object.keys(await searchParams).length!==0)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const school=await currentStageSummaryReader(token,scope.data).catch(()=>null);
 if(!school||await sessionToken()!==token)notFound();
 let value:StageSummaryResult|null=null,failed=false;
 try{value=await readStageSummary(token,scope.data);}catch(error){
  if(error instanceof ApiError&&error.status===401)redirect('/workspace');
  if(error instanceof ApiError&&[403,404].includes(error.status))notFound();
  failed=true;
 }
 if(await sessionToken()!==token||!await currentStageSummaryReader(token,scope.data).catch(()=>null)||await sessionToken()!==token)notFound();
 return <div className="page-shell"><RetainedReportGuard/><main id="content" tabIndex={-1} className="workspace-main">
  <nav className="breadcrumb" aria-label="Breadcrumb"><a href={stageSummaryPipelinePath(scope.data)}>Back to selected admission pipeline</a></nav>
  <h1>Recorded admission stage counts</h1>
  <p>One complete current observation of the selected pipeline. These are recorded case rows, not unique applicants, historical stage movement, a conversion rate or a funnel.</p>
  <p>An admitted case outcome does not establish that the applicant has been enrolled. No applicant identities or case details are included.</p>
  {failed&&<p role="status">The complete exact stage counts could not be verified. No totals or partial results are shown.</p>}
  {value&&<StageRows value={value}/>}
 </main></div>;
}
