import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {schoolStaffAnnouncements} from '../../../../lib/staff-announcement-api';
import {scopedAnnouncementPath,staffAnnouncementPath,staffAnnouncementQuery,STAFF_ANNOUNCEMENT_PAGE,type AnnouncementScope}
  from '../../../../lib/staff-announcement-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {announcementAudiencePicker,exactAnnouncementAccess,staffAnnouncementAccess} from './access';
import {AnnouncementDraft} from './forms';

export const metadata:Metadata={title:'Staff announcements',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffAnnouncementList({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=staffAnnouncementQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const ctx=await staffAnnouncementAccess((await params).schoolId);
  const {school,token}=ctx;
  const {year,schoolClass,after}=query.data;
  const base=staffAnnouncementPath(school.id);
  const scope:AnnouncementScope|null=year&&schoolClass?{school:school.id,year,schoolClass}:
    !year?{school:school.id,year:null,schoolClass:null}:null;
  const exact=scope?await exactAnnouncementAccess(scope,false,ctx):null;
  const picker=!schoolClass?await announcementAudiencePicker(ctx,year):null;
  const records=scope?await academicView(schoolStaffAnnouncements(token,scope,after)):[];
  const shown=records.slice(0,STAFF_ANNOUNCEMENT_PAGE);
  const rows=exact?.canManage?shown:shown.filter(({state})=>state==='PUBLISHED');
  const next=records.length>STAFF_ANNOUNCEMENT_PAGE&&shown.at(-1)?.id;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Staff announcements" caption="In-app school communication">
    <p className="lead">Prepare announcements for an exact audience. Publishing is visible only inside Eduverse. No email, SMS or push is sent.</p>
    {year&&<p><Link prefetch={false} className="button secondary" href={base}>Go to school-wide announcements</Link></p>}
    {schoolClass&&year&&<p><Link prefetch={false} href={base+'?'+new URLSearchParams({year})}>Choose another class</Link></p>}
    {picker&&<section className={'panel attendance-roster '+styles.panel} aria-labelledby="choose-announcement-audience">
      <h2 id="choose-announcement-audience">{ctx.catalogRead&&!year?'Choose an academic year for class announcements':'Choose an exact class audience'}</h2>
      {ctx.catalogRead&&!year?
        (picker.years.length?<ul className="academic-list">{picker.years.map((row)=><li key={row.id}>
          <strong>{row.label}</strong><Link className="button secondary" prefetch={false} href={base+'?'+new URLSearchParams({year:row.id})}
            aria-label={'Select year '+row.label}>Select year</Link>
        </li>)}</ul>:<p>No academic years are available.</p>):
        (picker.classes.length?<ul className="academic-list">{picker.classes.map((row)=><li key={row.yearId+':'+row.classId}>
          <div><strong>{row.label} · Section {row.section}</strong><p>{row.yearLabel}</p></div>
          <Link prefetch={false} className="button secondary" href={scopedAnnouncementPath({school:school.id,year:row.yearId,schoolClass:row.classId})}
            aria-label={'Open announcements for '+row.label+' section '+row.section+', '+row.yearLabel}>Open class</Link>
        </li>)}</ul>:<p>No eligible class audiences are available.</p>)}
    </section>}
    {scope&&exact&&<div className={'attendance-roster '+styles.layout+(exact.canManage?' '+styles.columns:'')}>
      <section className={'panel '+styles.panel} aria-labelledby="staff-announcement-list">
        <h2 id="staff-announcement-list">{scope.schoolClass?'Class announcements':'School-wide announcements'}</h2>
        <p className="hint">{exact.audience}{exact.canManage?'':' · Published announcements only'}</p>
        {rows.length?<ul className={styles.items}>{rows.map((item)=><li className={styles.item} key={item.id}>
          <h3><Link prefetch={false} href={scopedAnnouncementPath(scope,item.id,after)}>{item.title}</Link></h3>
          <p>{item.state==='DRAFT'?'Private draft':item.state==='PUBLISHED'?'Published in Eduverse':'Withdrawn permanently'}</p>
        </li>)}</ul>:<p>No announcements are visible in this audience.</p>}
        {(after||next)&&<nav aria-label="Announcement pages" className="pagination">
          {after&&<Link prefetch={false} href={scopedAnnouncementPath(scope)}>First page</Link>}
          {next&&<Link prefetch={false} href={scopedAnnouncementPath(scope,undefined,next)}>Next page</Link>}
        </nav>}
      </section>
      {exact.canManage&&<section className={'panel '+styles.panel} aria-labelledby="announcement-create">
        <h2 id="announcement-create">Create a private announcement</h2>
        <AnnouncementDraft key={exact.audience} scope={scope} audience={exact.audience} listAfter={after}/>
      </section>}
    </div>}
  </HomeworkFrame>;
}
