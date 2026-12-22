import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {getSchoolCampus} from '../../../../../lib/campus-directory-api';
import {CAMPUS_ACCESS_MANAGE,campusGrantReceiptPath} from '../../../../../lib/campus-grant-receipt-api';
import {campusBrowsePath,campusId,campusSearch,canEditCampus} from '../../../../../lib/campus-directory-contracts';
import {HomeworkFrame} from '../../homework/frame';
import {campusAccess,campusReviewTicket} from '../access';
import {ReviewedCampusEditor} from '../campus-controls';

export const metadata:Metadata={title:'Campus directory entry',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function CampusDetail({params,searchParams}:{params:Promise<{schoolId:string;campusId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const selection=await params, id=campusId.safeParse(selection.campusId);
  const query=campusSearch.safeParse(await searchParams);
  if(!id.success||!query.success)notFound();
  const {school,token,canManage}=await campusAccess(selection.schoolId,'read');
  const row=await academicView(getSchoolCampus(token,school.id,id.data));
  const ticket=canManage&&canEditCampus(row)?await campusReviewTicket(school.id,school.displayName,row):null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private campus directory" title="Campus directory entry">
    <p><a href={campusBrowsePath(school.id,query.data)}>Back to campus directory</a></p>
    <section className="panel" aria-labelledby="exact-campus">
      <h2 id="exact-campus">{row.label}</h2>
      <dl className="summary-grid">
        <div><dt>Campus code</dt><dd>{row.code}</dd></div>
        <div><dt>Directory state</dt><dd>{row.state==='ACTIVE'?'Active':'Retired'}</dd></div>
        <div><dt>Revision</dt><dd>{row.revision}</dd></div>
      </dl>
      {row.state==='RETIRED'&&<p>Retirement is permanent. This code remains reserved and the campus cannot be edited or reactivated.</p>}
      {school.permissions.includes(CAMPUS_ACCESS_MANAGE)&&<p><a className="button secondary" href={campusGrantReceiptPath(school.id,row.id)}>Check a known grant receipt for this campus</a></p>}
    </section>
    {ticket&&<section className="panel" aria-labelledby="change-campus">
      <h2 id="change-campus">Change this campus entry</h2>
      <ReviewedCampusEditor prior={row} schoolName={school.displayName} returnPath={campusBrowsePath(school.id,query.data,row.id)} ticket={ticket}/>
    </section>}
  </HomeworkFrame>;
}
