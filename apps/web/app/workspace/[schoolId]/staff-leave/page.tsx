import type {Metadata} from 'next';
import {staffLeaveAdminPath} from '../../../../lib/staff-leave-admin-contracts';
import {HomeworkFrame} from '../homework/frame';
import {staffLeaveAdminAccess} from './access';

export const metadata:Metadata={title:'Staff leave administration',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffLeaveAdministration({params}:{params:Promise<{schoolId:string}>}){
  const {school,grants,schoolToday}=await staffLeaveAdminAccess((await params).schoolId);
  return <HomeworkFrame title="Staff leave administration" caption="Private school operations" schoolId={school.id} schoolName={school.displayName}>
    <p className="lead">Configure categories or review pending requests from other staff, depending on your permissions. No reason text, medical records or attachments are collected.</p>
    <p>School date: <time dateTime={schoolToday}>{schoolToday}</time>.</p>
    <nav className="workspace-tools" aria-label="Staff leave administration tools">
      {grants.canReview&&<a className="button secondary" href={staffLeaveAdminPath(school.id,'review')}>Open pending review queue</a>}
      {grants.canConfigure&&<a className="button secondary" href={staffLeaveAdminPath(school.id,'categories')}>Configure leave categories</a>}
    </nav>
  </HomeworkFrame>;
}
