import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {staffConferenceSlots} from '../../../../lib/staff-conference-api';
import {CONFERENCE_PAGE,conferenceOperationAllowed,conferenceFilters,conferencePath,conferenceSlotCheckPath} from '../../../../lib/staff-conference-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {conferenceChoices,exactConferenceClass,staffConferenceAccess} from './access';
import {ChangeConferenceForm,PlanOwnConferenceForm} from './forms';
import {ConferenceTimes} from './times';

export const metadata:Metadata={title:'Class conference slots',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ConferenceSlotsPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=conferenceFilters.safeParse(await searchParams);
  if(!query.success)notFound();
  const {year,class:cls,after}=query.data;
  const access=await staffConferenceAccess((await params).schoolId);
  const {school,token,timezone,hasCatalogue,canManageReservations}=access;
  const base=conferencePath(school.id),scope=year&&cls?{school:school.id,year,cls}:null;
  const picker=scope?null:await conferenceChoices(access,year);
  const exact=scope?await exactConferenceClass(access,scope):null;
  const records=scope?await academicView(staffConferenceSlots(token,scope,after)):[];
  const rows=records.slice(0,CONFERENCE_PAGE),next=records.length>CONFERENCE_PAGE&&rows.at(-1)?.id;
  const audience=exact?exact.label+' · Section '+exact.section+' · '+exact.yearLabel:'Staff conferences';
  const url=conferencePath(school.id,{year,class:cls,after});
  const now=Date.now();
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Class conference slots" caption={audience}>
    <p className="lead">Plan your own parent–teacher conference slots for an exact assigned class. Eduverse does not send invitations, create calendar events, or open video meetings.</p>
    <p>School timezone: {timezone}.</p>
    {scope&&<p><a className="button secondary" href={base}>Choose another class</a></p>}
    {picker&&hasCatalogue&&!year&&<section className={'panel '+styles.panel}>
      <h2>Choose an academic year</h2>
      {picker.years.length?<ul className="academic-list">{picker.years.map(item=><li key={item.id}>
        <strong>{item.label}</strong><a href={conferencePath(school.id,{year:item.id})} aria-label={'Select year '+item.label}>Select year</a>
      </li>)}</ul>:<p>No academic years are available.</p>}
    </section>}
    {picker&&(!hasCatalogue||year)&&<section className={'panel '+styles.panel}>
      <h2>{hasCatalogue?'Choose a class':'Choose an assigned class'}</h2>
      {picker.choices.length?<ul className="academic-list">{picker.choices.map(item=><li key={item.yearId+':'+item.classId}>
        <div><strong>{item.label} · Section {item.section}</strong><p>{item.yearLabel}</p></div>
        <a href={conferencePath(school.id,{year:item.yearId,class:item.classId})}
          aria-label={'Open conference slots for '+item.label+' section '+item.section+', '+item.yearLabel}>Open class</a>
      </li>)}</ul>:<p>No eligible classes are available.</p>}
      {hasCatalogue&&year&&<a href={base}>Choose another year</a>}
    </section>}
    {scope&&exact&&<div className={styles.layout+(exact.canSelfPlan?' '+styles.columns:'')}>
      <section className={'panel '+styles.panel} aria-labelledby="exact-class-conferences">
        <h2 id="exact-class-conferences">Slots for this class</h2>
        {rows.length?<ul className={styles.items}>{rows.map(row=><li key={row.id} className={styles.item}>
          <h3>{row.label}</h3><p>Facilitator: {row.facilitatorLabel}</p>
          <ConferenceTimes start={row.startsAt} end={row.endsAt} timezone={row.timezone}/>
          <p><a className="text-link" href={conferenceSlotCheckPath(scope,row.id,after)}>Check exact status</a></p>
          <p>{row.state==='CANCELLED'?'Cancelled':row.reserved?'Reserved':Date.parse(row.startsAt)<=now?'Past':'Open and unreserved'}</p>
          {conferenceOperationAllowed(row,'cancel',canManageReservations,now)&&<ChangeConferenceForm key={row.id+':'+row.revision}
            scope={scope} operation="cancel" audience={audience} url={url} slot={row} after={after}/>}
          {conferenceOperationAllowed(row,'release-reservation',canManageReservations,now)&&<ChangeConferenceForm key={row.id+':'+row.revision}
            scope={scope} operation="release-reservation" audience={audience} url={url} slot={row} after={after}/>}
        </li>)}</ul>:<p>No slots on this page.</p>}
        {(after||next)&&<nav className="pagination" aria-label="Conference slot pages">
          {after&&<a href={conferencePath(school.id,{year,class:cls})}>First page</a>}
          {next&&<a href={conferencePath(school.id,{year,class:cls,after:next})}>Next page</a>}
        </nav>}
      </section>
      {exact.canSelfPlan?<section className={'panel '+styles.panel} aria-label="Plan a conference slot">
        <h2>Plan a slot for yourself</h2>
        <PlanOwnConferenceForm scope={scope} timezone={timezone} audience={audience} url={url} now={now}
          year={{startsOn:exact.startsOn,endsOn:exact.endsOn}}/>
      </section>:exact.canSelfPlan===null?
        <p role="status">Could not check your own class assignment. Reload this class before planning a slot.</p>:
        <p>Planning a slot here requires your own exact class assignment. This workspace does not plan slots for another facilitator.</p>}
    </div>}
  </HomeworkFrame>;
}
