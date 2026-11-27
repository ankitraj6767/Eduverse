import type {Metadata} from 'next';
import {staffSurveyHome} from '../../../../../lib/staff-survey-admin-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {staffSurveyAdminAccess} from '../access';
import {SurveyDraftForm} from '../forms';

export const metadata:Metadata={title:'New staff survey draft',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function NewStaffSurvey({params}:{params:Promise<{schoolId:string}>}){
  const {school,caps}=await staffSurveyAdminAccess((await params).schoolId,'canManage');
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Staff surveys" title="Create a survey draft">
    <p><a href={staffSurveyHome(school.id)}>Back to survey administration</a></p>
    <section className="panel"><SurveyDraftForm school={school.id} guidance={caps.authorGuidance} definition={null}/></section>
  </HomeworkFrame>;
}
