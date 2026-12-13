import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView,signedSchool } from '../../../../lib/academic-view';
import { key } from '../../../../lib/auth';
import { getStaffSurveyCapabilities } from '../../../../lib/staff-survey-capability-api';
import { getMySurveyInvitations,readMySurveyBallot } from '../../../../lib/my-staff-survey-api';
import { MY_STAFF_SURVEY_PAGE,mySurveyQuery,mySurveyUrl,type MySurveyChoice } from '../../../../lib/my-staff-survey-contracts';
import { staffSurveyResultsPath } from '../../../../lib/staff-survey-admin-contracts';
import { staffSurveyGrants } from '../../../../lib/staff-survey-capability-contracts';
import { openMySurvey,sealMySurvey,staffBallotDigest } from '../../../../lib/my-staff-survey-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { ConfidentialBallot } from './ballot';
import styles from './surveys.module.css';

export const metadata:Metadata={title:'My staff surveys',robots:{index:false,follow:false},referrer:'no-referrer',
  formatDetection:{telephone:false,address:false,email:false}};
export const dynamic='force-dynamic';

export default async function MyStaffSurveys({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=mySurveyQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  const capability=await academicView(getStaffSurveyCapabilities(token,school.id));
  if(!capability.canRespond)notFound();
  const {selection}=query.data;
  const view=selection?await openMySurvey(key(),token,school.id,selection):null;
  if(selection&&(!view||view.kind==='prepare'||view.kind==='review'))notFound();
  const sign=(selected:MySurveyChoice)=>sealMySurvey(key(),token,school.id,selected);
  const link=async(selected:MySurveyChoice)=>mySurveyUrl(school.id,await sign(selected));
  const [listLink,loaded,ballotRead]=await Promise.all([
    link({kind:'list'}),
    view?.kind==='list'?academicView(getMySurveyInvitations(token,school.id,view.after)):[],
    view?.kind==='ballot'?academicView(readMySurveyBallot(token,school.id,view.survey)):null,
  ]);
  const ballot=ballotRead?.ballot;
  const grants=staffSurveyGrants(school.permissions,capability);
  let closedResults:string|null=null;
  if(ballotRead?.privateClosed&&grants.canRespond&&grants.canReadResults){
    // Do not disclose the canonical result URL using a grant that may have changed during the ballot read.
    const current=await signedSchool(school.id);
    if(current.token!==token)notFound();
    const currentCaps=await academicView(getStaffSurveyCapabilities(current.token,current.school.id));
    const currentGrants=staffSurveyGrants(current.school.permissions,currentCaps);
    if(!currentGrants.canRespond)notFound();
    if(currentGrants.canReadResults)closedResults=staffSurveyResultsPath(current.school.id,ballotRead.ballot.id);
  }
  const list=loaded.slice(0,MY_STAFF_SURVEY_PAGE);
  const [entries,next,prepare,statusUrl]=await Promise.all([
    Promise.all(list.map(async({id,title})=>({title,url:await link({kind:'ballot',survey:id})}))),
    loaded.length>list.length?link({kind:'list',after:list.at(-1)!.id}):null,
    ballot?.state==='OPEN'&&!ballot.submitted?sign({kind:'prepare',survey:ballot.id,digest:staffBallotDigest(ballot)}):null,
    ballot?link({kind:'ballot',survey:ballot.id}):null,
  ]);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="My staff surveys">
    <RevalidatePrivatePage/>
    <div className={styles.surveys}>
      <section className="panel" aria-labelledby="staff-survey-privacy"><h2 id="staff-survey-privacy">Confidential, not anonymous</h2>
        <p>{ballot?.privacyNotice??capability.privacyNotice}</p><p>Do not add names, contact details, health information, or other personal information.</p>
      </section>
      {view?.kind!=='list'&&<p><a className="button secondary" href={listLink}>{ballot?'Back to open surveys':'View open surveys'}</a></p>}
      {view?.kind==='list'&&<section className="panel" aria-labelledby="staff-survey-invitations"><h2 id="staff-survey-invitations">Open staff surveys</h2>
        {entries.length?<ul className="academic-list">{entries.map(({title,url})=><li key={url}><a href={url}>{title}</a></li>)}</ul>:
          <p>No open staff surveys are available on this page.</p>}
        {(view.after||next)&&<nav className="pagination" aria-label="Staff survey pages">
          {view.after&&<a href={listLink}>First page</a>}{next&&<a href={next}>Next page</a>}
        </nav>}
      </section>}
      {ballot&&<section className="panel" aria-labelledby="staff-survey-ballot"><h2 id="staff-survey-ballot">{ballot.title}</h2>
        {ballot.submitted?<p role="status">Response submitted. Your selections are not displayed.</p>:
          ballot.state==='CLOSED'?<p>This survey is closed. No response is recorded for this account.</p>:
          prepare&&statusUrl?<ConfidentialBallot school={school.id} key={prepare} selection={prepare} statusUrl={statusUrl} questions={ballot.questions}/>:null}
        {ballot.state==='CLOSED'&&ballot.submitted&&<p>This survey is closed.</p>}
        {closedResults&&<p><a href={closedResults}>View closed survey results</a></p>}
      </section>}
    </div>
  </HomeworkFrame>;
}
