import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {readStaffSurveyResults} from '../../../../../../lib/staff-survey-admin-api';
import {staffSurveyHome,staffSurveyResultsPath} from '../../../../../../lib/staff-survey-admin-contracts';
import {staffSurveyId} from '../../../../../../lib/staff-survey-capability-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {staffSurveyAdminAccess} from '../../access';

export const metadata:Metadata={title:'Closed survey results',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactClosedResults({params}:{params:Promise<{schoolId:string;surveyId:string}>}){
  const {schoolId,surveyId}=await params;
  const id=staffSurveyId.safeParse(surveyId);
  if(!id.success)notFound();
  const {school,token}=await staffSurveyAdminAccess(schoolId,'canReadResults');
  const result=await academicView(readStaffSurveyResults(token,{school:school.id,survey:id.data}));
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Staff surveys" title="Closed survey results">
    <p><a href={staffSurveyHome(school.id)}>Back to survey administration</a></p>
    {result===null?<section className="panel" aria-labelledby="closed-survey-unavailable">
      <h2 id="closed-survey-unavailable">Results temporarily unavailable</h2>
      <p>A complete result could not be confirmed.</p>
      <p><a href={staffSurveyResultsPath(school.id,id.data)}>Check these results again</a></p>
    </section>:<section className="panel" aria-labelledby="closed-survey-title">
      <h2 id="closed-survey-title">{result.title}</h2>
      <p>{result.privacyNotice}</p>
      <p className="hint">Only combined counts allowed by the survey privacy rules are shown. There are no totals or individual answers.</p>
      {result.questions.map(question=><section key={question.questionIndex} aria-labelledby={'survey-result-'+question.questionIndex}>
        <h3 id={'survey-result-'+question.questionIndex}>{question.questionIndex+1}. {question.prompt}</h3>
        {question.status==='SUPPRESSED'?<p>Counts hidden under the survey privacy rules.</p>:
          <dl>{question.counts.map(cell=><div key={cell.choiceIndex}><dt>{cell.label}</dt><dd>{cell.count}</dd></div>)}</dl>}
      </section>)}
    </section>}
  </HomeworkFrame>;
}
