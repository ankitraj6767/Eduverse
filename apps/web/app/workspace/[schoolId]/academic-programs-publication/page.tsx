import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {ApiError} from '../../../../lib/api';
import {signedSchool} from '../../../../lib/academic-view';
import {key} from '../../../../lib/auth';
import {readProgramsPublication} from '../../../../lib/academic-programs-publication-api';
import {ACADEMIC_PROGRAMS_PUBLISH,selectProgramsPublication} from '../../../../lib/academic-programs-publication-contracts';
import {sealProgramsPublication} from '../../../../lib/academic-programs-publication-ticket';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';
import {ProgramsPublicationControl} from './controls';

export const metadata:Metadata={
  title:'Review Academic Programs publication',robots:{index:false,follow:false,noarchive:true},referrer:'same-origin',
};
export const dynamic='force-dynamic';

export default async function ProgramsPublicationPage({params}:{params:Promise<{schoolId:string}>}) {
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(ACADEMIC_PROGRAMS_PUBLISH))notFound();
  const view=await readProgramsPublication(token,school.id).catch((err:unknown)=>{
    if(err instanceof ApiError&&[401,403,404].includes(err.status))notFound();
    return null;
  });
  const publish=view&&selectProgramsPublication(view,'publish'),withdraw=view&&selectProgramsPublication(view,'withdraw');
  const [publishTicket,withdrawTicket]=await Promise.all([
    publish&&sealProgramsPublication(key(),token,school.id,'publish',publish),
    withdraw&&sealProgramsPublication(key(),token,school.id,'withdraw',withdraw),
  ]);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School website" title="Review Academic Programs publication">
    <RevalidatePrivatePage/>
    {!view?<p>Publication review is temporarily unavailable. Reload this page before trying again.</p>:<>
      <p>Publication revision {view.publicationRevision}. {view.publishedDraftRevision===null
        ?'No draft is currently published.':'Currently published draft revision '+view.publishedDraftRevision+'.'}</p>
      <section className="panel" aria-labelledby="programs-review-draft">
        <h2 id="programs-review-draft">Latest saved draft (private review)</h2>
        {view.draft?<><p>Draft revision {view.draftRevision}</p><h3>{view.draft.title}</h3>
          {view.draft.blocks.map(block=><section key={block.kind}>
            <h4>{block.heading}</h4>
            {block.kind==='PROGRAMS'?<ul>{block.items.map(item=><li key={item.title}><strong>{item.title}</strong><p>{item.summary}</p></li>)}</ul>
              :<p>{block.body}</p>}
          </section>)}</>:<p>There is no saved Academic Programs draft.</p>}
        {publishTicket?<ProgramsPublicationControl school={school.id} action="publish" ticket={publishTicket}/>
          :<p>Publishing the latest draft is not available.</p>}
      </section>
      {withdrawTicket&&<section className="panel" aria-labelledby="programs-review-withdraw">
        <h2 id="programs-review-withdraw">Withdraw currently published draft revision {view.publishedDraftRevision}</h2>
        <p>This removes the current publication without deleting any drafts. The private preview above shows the latest saved draft, not necessarily the published revision.</p>
        <ProgramsPublicationControl school={school.id} action="withdraw" ticket={withdrawTicket}/>
      </section>}
    </>}
  </HomeworkFrame>;
}
