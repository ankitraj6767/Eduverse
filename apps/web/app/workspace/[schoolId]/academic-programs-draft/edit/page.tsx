import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {key} from '../../../../../lib/auth';
import {readAcademicProgramsDraft} from '../../../../../lib/academic-programs-draft-api';
import {ACADEMIC_PROGRAMS_DRAFT,academicProgramsExpectedRevision} from '../../../../../lib/academic-programs-draft-contracts';
import {sealProgramsDraft} from '../../../../../lib/academic-programs-draft-ticket';
import {HomeworkFrame} from '../../homework/frame';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {ProgramsDraftEditor} from './editor';

export const metadata:Metadata={
  title:'Edit private Academic Programs draft',robots:{index:false,follow:false,noarchive:true},referrer:'no-referrer',
};
export const dynamic='force-dynamic';

export default async function EditProgramsDraft({params}:{params:Promise<{schoolId:string}>}){
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(ACADEMIC_PROGRAMS_DRAFT))notFound();
  const saved=await academicView(readAcademicProgramsDraft(token,school.id));
  const url='/workspace/'+school.id+'/academic-programs-draft';
  const ticket=academicProgramsExpectedRevision.safeParse(saved.revision).success
    ? await sealProgramsDraft(key(),token,school.id,saved.revision):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School website" title="Edit private Academic Programs draft">
    <RevalidatePrivatePage/>
    <p>Each confirmed change saves one private revision. This editor cannot publish the school website.</p>
    <p>Leave this tab open to retain unsaved text. It is not stored on this device or saved automatically.</p>
    {ticket?<ProgramsDraftEditor school={school.id} saved={saved} ticket={ticket} readUrl={url}/>:
      <p>This draft cannot accept another revision. <a href={url}>View the saved draft</a>.</p>}
  </HomeworkFrame>;
}
