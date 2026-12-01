import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {IncompleteCampusPage,listSchoolCampuses} from '../../../../lib/campus-directory-api';
import {campusBrowsePath,campusPath,campusRowsForPage,campusSearch,type CampusSearch} from '../../../../lib/campus-directory-contracts';
import {HomeworkFrame} from '../homework/frame';
import {campusAccess,campusReviewTicket} from './access';
import {ReviewedCampusEditor} from './campus-controls';

export const metadata:Metadata={title:'Campus directory',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

const pageFilters: readonly {state: CampusSearch['state']; label:string}[]=[
  {state:undefined,label:'All statuses'},{state:'active',label:'Active'},{state:'retired',label:'Retired'},
];

export default async function CampusDirectory({params,searchParams}:{params:Promise<{schoolId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const {school,token,canRead,canManage}=await campusAccess((await params).schoolId);
  const query=campusSearch.safeParse(await searchParams);
  if(!query.success||(!canRead&&(query.data.after!==undefined||query.data.state!==undefined)))notFound();
  const {after,state}=query.data;
  const href=campusPath(school.id);
  const [page,ticket]=await Promise.all([
    canRead?academicView(listSchoolCampuses(token,school.id,after).catch((error:unknown)=>{
      if(error instanceof IncompleteCampusPage)return 'incomplete' as const;
      throw error;
    })):null,
    canManage?campusReviewTicket(school.id,school.displayName,null):null,
  ]);
  const rows=page&&page!=='incomplete'?campusRowsForPage(page.rows,state):[];
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school setup" title="Campus directory">
    <p className="lead">This private directory records campus codes and labels. It does not change campus access or assign students, classes or transport routes.</p>
    {page==='incomplete'?<section className="panel" aria-labelledby="campus-page-unavailable">
      <h2 id="campus-page-unavailable">This campus directory page could not be verified</h2>
      <p role="status">No campus entries are shown until the complete page can be checked.</p>
      <p><a className="button secondary" href={campusBrowsePath(school.id,{after,state})}>Retry this campus page</a></p>
    </section>:page?<section className="panel" aria-labelledby="campus-entries">
      <h2 id="campus-entries">Campus entries</h2>
      <p id="campus-filter-scope" className="hint">Filter by status on this page only. Other pages may contain more matches.</p>
      <nav className="pagination" aria-label="Filter campus status on this page" aria-describedby="campus-filter-scope">
        {pageFilters.map(option=><a key={option.label} className={state===option.state?'button':'button secondary'}
          aria-current={state===option.state?'page':undefined} href={campusBrowsePath(school.id,{after,state:option.state})}>{option.label}</a>)}
      </nav>
      {!rows.length?<p>{state?'No '+state+' campus entries on this page.':after?'No further campus entries.':'No campus entries have been recorded.'}</p>:<ul className="directory">
        {rows.map(row=><li key={row.id}>
          <a href={campusBrowsePath(school.id,{after,state},row.id)}>{row.code} · {row.label}</a>{' '}
          <span>{row.state==='ACTIVE'?'Active':'Retired'}</span>
        </li>)}
      </ul>}
      {(after||page.next)&&<nav aria-label="Campus directory pages" className="pagination">
        {after&&<a className="button secondary" href={campusBrowsePath(school.id,{state})}>First campus page</a>}
        {page.next&&<a className="button secondary" href={campusBrowsePath(school.id,{after:page.next,state})}>Next campus page</a>}
      </nav>}
    </section>:<p>This account may create an entry but cannot view existing campus records.</p>}
    {ticket?<section className="panel" aria-labelledby="new-campus">
      <h2 id="new-campus">Create a campus entry</h2>
      <ReviewedCampusEditor schoolName={school.displayName} returnPath={href} ticket={ticket}/>
    </section>:<p>This account can read the directory but cannot change it.</p>}
  </HomeworkFrame>;
}
