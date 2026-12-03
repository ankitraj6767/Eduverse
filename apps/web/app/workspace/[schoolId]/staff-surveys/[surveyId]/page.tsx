import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {readStaffSurveyDefinition} from '../../../../../lib/staff-survey-admin-api';
import {staffSurveyHome,staffSurveyResultsPath,staffSurveyStateLabel} from '../../../../../lib/staff-survey-admin-contracts';
import {staffSurveyId} from '../../../../../lib/staff-survey-capability-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {staffSurveyAdminAccess} from '../access';
import {SurveyDraftForm,SurveyExactDraftReview,SurveyStateForm} from '../forms';
import {SurveyQuestions} from '../review';

export const metadata:Metadata={title:'Staff survey definition',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactStaffSurvey({params}:{params:Promise<{schoolId:string;surveyId:string}>}){
  const {schoolId,surveyId}=await params;
  const id=staffSurveyId.safeParse(surveyId);
  if(!id.success)notFound();
  const {school,token,caps,grants}=await staffSurveyAdminAccess(schoolId,'canManage');
  const scope={school:school.id,survey:id.data};
  const row=await academicView(readStaffSurveyDefinition(token,scope));
  const content=<>
    <section className="panel" aria-labelledby="saved-definition">
      <h2 id="saved-definition">{row.title}</h2>
      <p>{staffSurveyStateLabel[row.state]} · Survey ID {row.id} · Revision {row.revision}</p>
      <p>{row.state==='DRAFT'?'Saved draft questions, not yet open for responses.':'The published questions and choice order are fixed.'}</p>
      <SurveyQuestions draft={row}/>
      <SurveyStateForm scope={scope} definition={row}/>
      {row.state==='CLOSED'&&grants.canReadResults&&<p><a className="button secondary"
        href={staffSurveyResultsPath(school.id,row.id)}>View exact closed survey results</a></p>}
    </section>
    {row.state==='DRAFT'&&row.revision<Number.MAX_SAFE_INTEGER&&<section className="panel" aria-labelledby="edit-exact-draft">
      <h2 id="edit-exact-draft">Edit saved draft</h2>
      <SurveyDraftForm school={school.id} guidance={caps.authorGuidance} definition={row}/>
    </section>}
  </>;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Staff surveys" title="Exact survey definition">
    <p><a href={staffSurveyHome(school.id)}>Back to survey administration</a></p>
    {row.state==='DRAFT'&&row.revision<Number.MAX_SAFE_INTEGER
      ? <SurveyExactDraftReview key={[school.id,row.id,row.revision].join(':')}>{content}</SurveyExactDraftReview> : content}
  </HomeworkFrame>;
}
