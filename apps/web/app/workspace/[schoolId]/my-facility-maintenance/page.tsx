import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { key } from '../../../../lib/auth';
import { getMyMaintenanceCaps, getMyMaintenanceDetail, getMyMaintenanceHistory } from '../../../../lib/my-facility-maintenance-api';
import { MY_MAINTENANCE_PAGE, canCancelMyMaintenance, maintenanceKindLabel, maintenanceStateLabel, myMaintenanceQuery,
  myMaintenanceUrl, type MyMaintenanceChoice, type MyMaintenanceItem } from '../../../../lib/my-facility-maintenance-contracts';
import { openMyMaintenance, sealMyMaintenance } from '../../../../lib/my-facility-maintenance-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { MaintenanceCancellation, MaintenanceFacilitySelection, MaintenanceReferences, MaintenanceReport } from './forms';
import styles from './maintenance.module.css';

export const metadata:Metadata={
  title:'My facility maintenance',robots:{index:false,follow:false},referrer:'no-referrer',
  formatDetection:{telephone:false,address:false,email:false},
};
export const dynamic='force-dynamic';
const formatter = new Intl.DateTimeFormat('en',{timeZone:'UTC',dateStyle:'medium',timeStyle:'short'});
function Issue({row}:{row:MyMaintenanceItem}) {
  return <dl>
    <dt>Issue type</dt><dd>{maintenanceKindLabel[row.kind]}</dd><dt>Summary</dt><dd>{row.summary}</dd>
    <dt>Status</dt><dd>{maintenanceStateLabel[row.state]}</dd><dt>Reported</dt>
    <dd><time dateTime={row.reportedAt}>{formatter.format(Date.parse(row.reportedAt))} (UTC)</time></dd>
    <dt>Last changed</dt><dd><time dateTime={row.changedAt}>{formatter.format(Date.parse(row.changedAt))} (UTC)</time></dd>
  </dl>;
}
export default async function OwnFacilityMaintenance({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}) {
  const query=myMaintenanceQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!(await academicView(getMyMaintenanceCaps(token,school.id))).canReport)notFound();
  const {selection}=query.data;
  const view=selection?await openMyMaintenance(key(),token,school.id,selection):null;
  if(selection&&(!view||view.kind==='review-report'||view.kind==='review-cancel'))notFound();
  const sign=(chosen:MyMaintenanceChoice)=>sealMyMaintenance(key(),token,school.id,chosen);
  const link=async(chosen:MyMaintenanceChoice)=>myMaintenanceUrl(school.id,await sign(chosen));
  const exact=view?{category:view.category,facility:view.facility}:null;
  const result=view?.kind==='history'?await academicView(getMyMaintenanceHistory(token,school.id,view,view.after)):[];
  const report=view?.kind==='detail'||view?.kind==='cancel'?await academicView(getMyMaintenanceDetail(token,school.id,view,view.request)):null;
  const rows=result.slice(0,MY_MAINTENANCE_PAGE);
  const [history,reportForm,detail,cancelLink,cancelReview,next]=await Promise.all([
    exact?link({kind:'history',...exact}):null,
    exact?link({kind:'report',...exact}):null,
    exact&&view?.kind==='cancel'?link({kind:'detail',...exact,request:view.request}):null,
    exact&&view?.kind==='detail'&&report&&canCancelMyMaintenance(report)?link({kind:'cancel',...exact,request:report.id}):null,
    exact&&view?.kind==='cancel'&&report&&canCancelMyMaintenance(report)
      ?sign({kind:'review-cancel',...exact,request:report.id,revision:0}):null,
    exact&&result.length>rows.length?link({kind:'history',...exact,after:rows.at(-1)!.id}):null,
  ]);
  const entries=exact?await Promise.all(rows.map(async(row)=>({state:row.state,kind:row.kind,reportedAt:row.reportedAt,
    href:await link({kind:'detail',...exact,request:row.id})}))):[];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="My facility maintenance">
    <RevalidatePrivatePage />
    <div className={styles.maintenance}>
      <p className="lead">Report a physical issue or view only your own maintenance requests for the exact facility. This does not close a room or change its bookings.</p>
      {exact&&<nav aria-label="Maintenance options" className={styles.actions}>
        <a href={myMaintenanceUrl(school.id)}>Choose another facility</a>
        {history&&<a className="button secondary" href={history}>View my requests</a>}
        {reportForm&&<a className="button secondary" href={reportForm}>Report a physical issue</a>}
      </nav>}
      {!view&&<section className="panel" aria-labelledby="maintenance-selection"><h2 id="maintenance-selection">Choose a facility</h2>
        <MaintenanceFacilitySelection school={school.id}/>
      </section>}
      {view?.kind==='target'&&exact&&<section className="panel" aria-labelledby="selected-facility"><h2 id="selected-facility">Selected facility references</h2>
        <MaintenanceReferences {...exact}/>
      </section>}
      {view?.kind==='report'&&exact&&selection&&<section className="panel" aria-labelledby="maintenance-draft"><h2 id="maintenance-draft">Draft a maintenance request</h2>
        <MaintenanceReferences {...exact}/><MaintenanceReport key={selection} school={school.id} selection={selection}/>
      </section>}
      {view?.kind==='history'&&exact&&<section className="panel" aria-labelledby="maintenance-history"><h2 id="maintenance-history">My maintenance requests</h2>
        <MaintenanceReferences {...exact}/>
        {entries.length?<ul className="academic-list">{entries.map(({href,kind,state,reportedAt})=><li key={href}>
          <div><a href={href}>{maintenanceKindLabel[kind]}</a><p>{maintenanceStateLabel[state]} ·{' '}
            <time dateTime={reportedAt}>{formatter.format(Date.parse(reportedAt))} (UTC)</time></p></div>
        </li>)}</ul>:<p>No requests are recorded on this page.</p>}
        {(view.after||next)&&<nav className="pagination" aria-label="Maintenance request pages">
          {view.after&&history&&<a href={history}>First page</a>}{next&&<a href={next}>Next page</a>}
        </nav>}
      </section>}
      {exact&&report&&<section className="panel" aria-labelledby="exact-maintenance"><h2 id="exact-maintenance">
        {view?.kind==='cancel'?'Review exact cancellation':'Maintenance request details'}</h2>
        <MaintenanceReferences {...exact}/>
        <Issue row={report}/>
        {cancelLink&&<a className="button secondary" href={cancelLink}>Review cancellation</a>}
        {detail&&<p><a href={detail}>Back to current request</a></p>}
        {view?.kind==='cancel'&&(cancelReview?<MaintenanceCancellation key={cancelReview} school={school.id} selection={cancelReview}/>:
          <p>This request is no longer open and cannot be cancelled here.</p>)}
      </section>}
    </div>
  </HomeworkFrame>;
}
