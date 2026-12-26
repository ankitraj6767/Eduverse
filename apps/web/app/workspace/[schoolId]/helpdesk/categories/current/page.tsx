import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../../../lib/auth';
import {categoryObservationQuery,currentCategoryManager,openCategoryObservation,readCategoryObservation}
  from '../../../../../../lib/helpdesk-category-observation';
import {staffHelpdeskId,staffHelpdeskPath} from '../../../../../../lib/staff-helpdesk-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {RevalidatePrivatePage} from '../../../my-report-cards/print-controls';

export const metadata:Metadata={title:'Current helpdesk category record',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function CurrentHelpdeskCategory({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const id=staffHelpdeskId.safeParse((await params).schoolId);
  const query=categoryObservationQuery.safeParse(await searchParams);
  if(!id.success||!query.success)notFound();
  // Next reads a request cookie snapshot; matching its token again is not
  // proof that a different browser request has not rotated the session.
  // Current native membership and capability are checked on both sides.
  const token=await sessionToken();
  if(!token)redirect('/workspace');
  const selection=await openCategoryObservation(key(),token,id.data,query.data.selection);
  if(!selection)notFound();
  const before=await currentCategoryManager(token,id.data).catch(()=>null);
  if(!before||await sessionToken()!==token||!await openCategoryObservation(key(),token,id.data,query.data.selection))notFound();
  const row=await readCategoryObservation(token,selection).catch(()=>null);
  if(await sessionToken()!==token)notFound();
  const school=await currentCategoryManager(token,id.data).catch(()=>null);
  if(!school||school.slug!==before.slug||await sessionToken()!==token||
     !await openCategoryObservation(key(),token,id.data,query.data.selection))notFound();
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Current helpdesk category record" caption="Private configuration observation">
    <RevalidatePrivatePage/>
    <section className="panel" aria-labelledby="current-category">
      <h2 id="current-category">Current category record</h2>
      {row?<dl><dt>Code</dt><dd>{row.code}</dd><dt>Label</dt><dd>{row.label}</dd>
        <dt>Availability</dt><dd>{row.enabled?'Enabled for new tickets':'Disabled for new tickets'}</dd>
        <dt>Current revision</dt><dd>{row.revision}</dd></dl>:<p role="status">The exact current category could not be verified. No category details are shown.</p>}
      <p>This is an observation of the current record only. It does not confirm a previous save, and it never sends or retries a change.</p>
      <p><a href={staffHelpdeskPath(school.id,'categories')} referrerPolicy="no-referrer">Back to helpdesk categories</a></p>
    </section>
  </HomeworkFrame>;
}
