import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {listSchoolCampuses} from '../../../../lib/campus-directory-api';
import {campusPath,campusSearch} from '../../../../lib/campus-directory-contracts';
import {HomeworkFrame} from '../homework/frame';
import {campusAccess,campusReviewTicket} from './access';
import {ReviewedCampusEditor} from './campus-controls';

export const metadata:Metadata={title:'Campus directory',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function CampusDirectory({params,searchParams}:{params:Promise<{schoolId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const {school,token,canRead,canManage}=await campusAccess((await params).schoolId);
  const query=campusSearch.safeParse(await searchParams);
  if(!query.success||(!canRead&&query.data.after!==undefined))notFound();
  const href=campusPath(school.id);
  const [page,ticket]=await Promise.all([
    canRead?academicView(listSchoolCampuses(token,school.id,query.data.after)):null,
    canManage?campusReviewTicket(school.id,school.displayName,null):null,
  ]);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school setup" title="Campus directory">
    <p className="lead">This private directory records campus codes and labels. It does not change campus access or assign students, classes or transport routes.</p>
    {page?<section className="panel" aria-labelledby="campus-entries">
      <h2 id="campus-entries">Campus entries</h2>
      {!page.rows.length?<p>{query.data.after?'No further campus entries.':'No campus entries have been recorded.'}</p>:<ul className="directory">
        {page.rows.map(row=><li key={row.id}>
          <a href={campusPath(school.id,row.id)}>{row.code} · {row.label}</a>{' '}
          <span>{row.state==='ACTIVE'?'Active':'Retired'}</span>
        </li>)}
      </ul>}
      {(query.data.after||page.next)&&<nav aria-label="Campus directory pages" className="pagination">
        {query.data.after&&<a className="button secondary" href={href}>First campus page</a>}
        {page.next&&<a className="button secondary" href={href+'?'+new URLSearchParams({after:page.next})}>Next campus page</a>}
      </nav>}
    </section>:<p>This account may create an entry but cannot view existing campus records.</p>}
    {ticket?<section className="panel" aria-labelledby="new-campus">
      <h2 id="new-campus">Create a campus entry</h2>
      <ReviewedCampusEditor schoolName={school.displayName} returnPath={href} ticket={ticket}/>
    </section>:<p>This account can read the directory but cannot change it.</p>}
  </HomeworkFrame>;
}
