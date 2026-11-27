import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {key} from '../../../../lib/auth';
import {getQuickLinkConfiguration} from '../../../../lib/workspace-quick-links-api';
import {quickLinkLabel,WORKSPACE_QUICK_LINKS_CONFIGURE} from '../../../../lib/workspace-quick-links-contracts';
import {sealQuickLinkReview} from '../../../../lib/workspace-quick-links-ticket';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';
import {WorkspaceQuickLinkEditor} from './editor';

export const metadata:Metadata={title:'Workspace quick link settings',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function WorkspaceQuickLinkSettings({params}:{
  params:Promise<{schoolId:string}>;
}){
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(WORKSPACE_QUICK_LINKS_CONFIGURE))notFound();
  const configuration=await academicView(getQuickLinkConfiguration(token,school.id));
  const ticket=configuration.revision<Number.MAX_SAFE_INTEGER
    ? await sealQuickLinkReview(key(),token,{school:school.id,expectedRevision:configuration.revision}) : null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school configuration" title="Workspace quick link settings">
    <RevalidatePrivatePage/>
    <p>Set an optional order for the four supported staff tools. This is not a personal preference or a way to grant access.</p>
    {ticket?<WorkspaceQuickLinkEditor key={configuration.revision} school={school.id} initial={configuration} ticket={ticket}/>:
      <section className="panel"><h2>Saved order</h2>
        {configuration.links.length?<ol>{configuration.links.map((code)=><li key={code}>{quickLinkLabel(code)}</li>)}</ol>:<p>No tools are pinned.</p>}
        <p>This configuration can no longer accept another revision.</p>
      </section>}
  </HomeworkFrame>;
}
