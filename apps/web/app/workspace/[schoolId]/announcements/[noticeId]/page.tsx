import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {exactStaffAnnouncement,IncompleteStaffAnnouncement} from '../../../../../lib/staff-announcement-api';
import {announcementDraftEditPath,exactAnnouncementQuery,nextAnnouncementState,newsId,scopedAnnouncementPath,type AnnouncementScope}
  from '../../../../../lib/staff-announcement-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {exactAnnouncementAccess} from '../access';
import {AnnouncePublication,EditAnnouncementDraft} from '../forms';

export const metadata:Metadata={title:'Exact staff announcement',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffAnnouncementDetail({params,searchParams}:{
  params:Promise<{schoolId:string;noticeId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params;
  const id=newsId.safeParse(raw.noticeId),schoolId=newsId.safeParse(raw.schoolId),view=exactAnnouncementQuery.safeParse(await searchParams);
  if(!id.success||!schoolId.success||!view.success)notFound();
  const scope:AnnouncementScope='year' in view.data?{school:schoolId.data,year:view.data.year,schoolClass:view.data.schoolClass}:
    {school:schoolId.data,year:null,schoolClass:null};
  const {school,token,audience,canManage}=await exactAnnouncementAccess(scope);
  const {listAfter}=view.data;
  const editing=view.data.edit==='draft';
  if(editing&&!canManage)notFound();
  const back=scopedAnnouncementPath(scope,undefined,listAfter);
  const saved=scopedAnnouncementPath(scope,id.data,listAfter);
  const edit=announcementDraftEditPath(scope,id.data,listAfter);
  const item=await academicView(exactStaffAnnouncement(token,scope,id.data)).catch((error:unknown)=>{
    if(!(error instanceof IncompleteStaffAnnouncement))throw error;
    if(!canManage)notFound();
    return null;
  });
  if(!item)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
    title="Could not verify this announcement" caption="Staff announcements">
    <section className="panel">
      <p role="alert">The complete announcement could not be read. No text or editing and publication controls were shown.</p>
      <p><a className="button secondary" href={editing?edit:saved}>Check this announcement again</a></p>
      <a className="text-link" href={back}>Back to announcements for this audience</a>
    </section>
  </HomeworkFrame>;
  if((!canManage&&item.state!=='PUBLISHED')||(editing&&item.state!=='DRAFT'))notFound();
  const target=editing?null:nextAnnouncementState(item.state);
  const publishedAt=item.publishedAt===null?null:new Date(item.publishedAt);
  const firstPublication=publishedAt&&Number.isFinite(publishedAt.getTime())
    ? publishedAt.toISOString().slice(0,19).replace('T',' ')+' UTC' : null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title={item.title} caption="Staff announcements">
    <Link className="text-link" prefetch={false} href={back}>Back to announcements for this audience</Link>
    <section className={'panel attendance-roster '+styles.panel} aria-labelledby="review-exact-announcement">
      <h2 id="review-exact-announcement">Exact announcement text</h2>
      <p><strong>Audience:</strong> {audience}</p>
      <p><strong>Status:</strong> {item.state==='DRAFT'?'Private draft':item.state==='PUBLISHED'?'Published in Eduverse':'Withdrawn permanently'}</p>
      {firstPublication&&item.publishedAt&&<p><strong>First published in Eduverse:</strong>{' '}
        <time dateTime={item.publishedAt}>{firstPublication}</time>
      </p>}
      <p className={styles.instructions}>{item.body}</p>
      {canManage&&item.state==='DRAFT'&&(editing
        ? <EditAnnouncementDraft scope={scope} announcement={item} editUrl={edit} savedUrl={saved}/>
        : <a className="button secondary" href={edit}>Edit private draft</a>)}
    </section>
    {canManage&&target&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="review-publication">
      <h2 id="review-publication">{target==='PUBLISHED'?'Review in-app publication':'Review permanent withdrawal'}</h2>
      <AnnouncePublication key={target+':'+item.revision} scope={scope} item={item} audience={audience} target={target} reloadUrl={saved}/>
    </section>}
  </HomeworkFrame>;
}
