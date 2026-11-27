import type {Metadata} from 'next';
import {HOMEPAGE_PUBLISH} from '../../../../lib/homepage-cms-contracts';
import {SchoolHomepageBlocks} from '../../../schools/school-homepage-blocks';
import {HomeworkFrame} from '../homework/frame';
import {staffHomepageAccess} from './access';
import {HomepageDraftForm,HomepagePointerForm} from './forms';

export const metadata:Metadata={title:'School homepage content',robots:{index:false,follow:false,noarchive:true}};
export const dynamic='force-dynamic';
export default async function SchoolHomepageContent({params}:{params:Promise<{schoolId:string}>}){
  const {school,workspace,grants}=await staffHomepageAccess((await params).schoolId);
  const {revision,draft,published}=workspace;
  const writable=revision<Number.MAX_SAFE_INTEGER;
  const holdsPublish=school.permissions.includes(HOMEPAGE_PUBLISH);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School website" title="School homepage content">
    <p className="lead">Edit and preview typed homepage sections privately. A different authorized staff member must publish the exact saved snapshot.
      This workspace does not manage domains, branding, admissions forms, uploads or site deployment.</p>
    <p>Workspace revision {revision}.</p>
    <section className="panel" aria-labelledby="homepage-draft">
      <h2 id="homepage-draft">Saved private draft</h2>
      {draft?.blocks.length?<SchoolHomepageBlocks blocks={draft.blocks} preview/>:
        <p>{draft?'The saved private draft has no sections.':'There is no saved homepage draft.'}</p>}
      {published&&draft?.id===published.id&&<p>This saved draft matches the current published snapshot.</p>}
      {draft&&grants.canPublish&&writable?<HomepagePointerForm school={school.id} snapshot={draft} revision={revision} change="publish"/>:
        holdsPublish&&draft&&draft.id!==published?.id&&<p>Publication is not available for this draft and account. A nonempty draft, a different authorized author and publisher, and a public school page are required.</p>}
    </section>
    <section className="panel" aria-labelledby="homepage-published">
      <h2 id="homepage-published">Published snapshot preview</h2>
      {published?<>
        <p>These are the last published custom sections. The public school page and website add-on must be enabled for visitors to see them.</p>
        <SchoolHomepageBlocks blocks={published.blocks} preview/>
        {grants.canWithdraw&&writable&&<HomepagePointerForm school={school.id} snapshot={published} revision={revision} change="withdraw"/>}
      </>:<p>There is no published custom snapshot. The school page may still show its built-in information.</p>}
    </section>
    {grants.canDraft&&writable&&<section className="panel" aria-labelledby="homepage-editor">
      <h2 id="homepage-editor">Edit homepage draft</h2>
      <HomepageDraftForm school={school.id} draft={draft} revision={revision}/>
    </section>}
  </HomeworkFrame>;
}
