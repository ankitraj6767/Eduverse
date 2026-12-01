import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {readAcademicProgramsDraft} from '../../../../lib/academic-programs-draft-api';
import {ACADEMIC_PROGRAMS_DRAFT,academicProgramsExpectedRevision} from '../../../../lib/academic-programs-draft-contracts';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';

export const metadata:Metadata={
  title:'Private Academic Programs draft',robots:{index:false,follow:false,noarchive:true},referrer:'no-referrer',
};
export const dynamic='force-dynamic';

export default async function AcademicProgramsDraftPage({params}:{params:Promise<{schoolId:string}>}){
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(ACADEMIC_PROGRAMS_DRAFT))notFound();
  const {revision,draft}=await academicView(readAcademicProgramsDraft(token,school.id));
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School website" title="Private Academic Programs draft">
    <RevalidatePrivatePage/>
    <p className="lead">View the saved draft for this school. Nothing is published from this page.</p>
    {academicProgramsExpectedRevision.safeParse(revision).success&&<p><a className="button secondary"
      href={'/workspace/'+school.id+'/academic-programs-draft/edit'}>Edit private draft</a></p>}
    {draft?<section className="panel" aria-labelledby="saved-programs-title">
      <h2 id="saved-programs-title">{draft.title}</h2>
      <p>Saved draft revision {revision}</p>
      {draft.blocks.map(block=><section key={block.kind}>
        <h3>{block.heading}</h3>
        {block.kind==='PROGRAMS'?<ul>{block.items.map(item=><li key={item.title}>
          <strong>{item.title}</strong><p>{item.summary}</p>
        </li>)}</ul>:<p>{block.body}</p>}
      </section>)}
    </section>:<p>There is no saved Academic Programs draft.</p>}
  </HomeworkFrame>;
}
