import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {listStaffSurveyDefinitions} from '../../../../lib/staff-survey-admin-api';
import {STAFF_SURVEY_PAGE,staffSurveyAuthorPath,staffSurveyHome,staffSurveyResultsPath,staffSurveyStateLabel}
  from '../../../../lib/staff-survey-admin-contracts';
import {staffSurveyId} from '../../../../lib/staff-survey-capability-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffSurveyAdminAccess} from './access';

export const metadata:Metadata={title:'Staff survey administration',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffSurveyAdmin({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<{after?:string|string[];survey?:string|string[]}>}){
  const {school,token,caps,grants}=await staffSurveyAdminAccess((await params).schoolId);
  const query=await searchParams;
  const after=staffSurveyId.optional().safeParse(query.after);
  if(grants.canManage&&!after.success)notFound();
  const rows=grants.canManage?await academicView(listStaffSurveyDefinitions(token,school.id,after.data)):[];
  const visible=rows.slice(0,STAFF_SURVEY_PAGE),last=visible.at(-1),base=staffSurveyHome(school.id);
  const exact=staffSurveyId.safeParse(query.survey);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Staff surveys" title="Survey administration">
    <p className="lead">{caps.privacyNotice}</p>
    {grants.canManage&&<section className="panel" aria-labelledby="survey-definition-heading">
      <h2 id="survey-definition-heading">Survey definitions</h2>
      <p><a className="button primary" href={base+'/new'}>Create a survey draft</a></p>
      {visible.length>0?<ul>{visible.map(row=><li key={row.id}>
        <p><a href={staffSurveyAuthorPath(school.id,row.id)}>{row.title}</a> · {staffSurveyStateLabel[row.state]}</p>
        {grants.canReadResults&&row.state==='CLOSED'&&<p><a href={staffSurveyResultsPath(school.id,row.id)}>View closed results for {row.title}</a></p>}
      </li>)}</ul>:<p className="hint">No survey definitions on this page.</p>}
      {(after.data||(last&&rows.length>STAFF_SURVEY_PAGE))&&<nav className="pagination" aria-label="Survey definition pages">
        {after.data&&<a className="button secondary" href={base}>First page</a>}
        {last&&rows.length>STAFF_SURVEY_PAGE&&<a className="button secondary" href={base+'?'+new URLSearchParams({after:last.id})}>Next page</a>}
      </nav>}
    </section>}
    {grants.canReadResults&&<section className="panel" aria-labelledby="survey-results-heading">
      <h2 id="survey-results-heading">Open closed survey results</h2>
      <p>Results require the exact known ID of a closed survey. There are no live counts, individual responses or exports.</p>
      <form method="get" action={base} className={styles.form} aria-label="Check known closed survey ID">
        <label>Known survey ID<input name="survey" required maxLength={36} autoComplete="off" defaultValue={exact.data}/></label>
        <button type="submit" className="button secondary">Check survey ID</button>
      </form>
      {query.survey!==undefined&&!exact.success&&<p role="alert">Enter the exact closed survey UUID.</p>}
      {exact.success&&<p><a className="button secondary" href={staffSurveyResultsPath(school.id,exact.data)}>View exact closed survey results</a></p>}
    </section>}
  </HomeworkFrame>;
}
