import type {Metadata} from 'next';
import {randomUUID} from 'node:crypto';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {ApiError} from '../../../../../../lib/api';
import {exactRoomRollCallHistory,UnverifiedCurrentRoomRollCall,UnverifiedRoomRollCallHistory,verifiedCurrentRoomRollCall}
  from '../../../../../../lib/hostel-attendance-api';
import {HOSTEL_ATTENDANCE_LABELS,HOSTEL_ATTENDANCE_PAGE,allowedRollCallDay,roomRollCallPath,roomRollCallQuery,roomRollCallScope}
  from '../../../../../../lib/hostel-attendance-contracts';
import {HOSTEL_READ,hostelInventoryPath} from '../../../../../../lib/hostel-inventory-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import styles from '../../../homework/homework.module.css';
import {exactRoomRollCallAccess} from './access';
import {MarkHostelAttendanceForm} from './form';

export const metadata:Metadata={title:'Exact hostel room attendance',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function RoomRollCall({params,searchParams}:{
  params:Promise<{schoolId:string;buildingId:string;roomId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,buildingId,roomId}=await params;
  const scope=roomRollCallScope.safeParse({school:schoolId,building:buildingId,room:roomId}),filter=roomRollCallQuery.safeParse(await searchParams);
  if(!scope.success||!filter.success)notFound();
  const room=scope.data,{after,mode}=filter.data;
  const {school,token,caps,grants}=await exactRoomRollCallAccess(room);
  if(!grants.canRead&&(mode||after))notFound();
  const day=filter.data.day??caps.schoolToday,base=roomRollCallPath(room);
  const roster=grants.canRead&&!mode?await academicView(verifiedCurrentRoomRollCall(token,room,after).catch(error=>{
    if(error instanceof UnverifiedCurrentRoomRollCall||
      (error instanceof ApiError&&[502,503,504].includes(error.status))||
      (error instanceof DOMException&&error.name==='TimeoutError'))return null;
    throw error;
  })):[];
  const historyRead=grants.canRead&&mode&&allowedRollCallDay(day,caps)?
    await academicView(exactRoomRollCallHistory(token,room,day,after).then(rows=>({kind:'verified' as const,rows})).catch(error=>{
      if(error instanceof ApiError&&error.status===400)return null;
      if(error instanceof UnverifiedRoomRollCallHistory)return {kind:'unverified' as const};
      throw error;
    })):null;
  const history=historyRead?.kind==='verified'?historyRead.rows:null,unverified=historyRead?.kind==='unverified';
  const table=mode?history:roster,rows=table?.slice(0,HOSTEL_ATTENDANCE_PAGE);
  const next=table&&table.length>HOSTEL_ATTENDANCE_PAGE&&rows?.at(-1)?.allocationId;
  const format=new Intl.DateTimeFormat('en-GB',{timeZone:caps.timezone,dateStyle:'medium',timeStyle:'short'});
  return <HomeworkFrame title="Exact hostel room attendance" caption="Private hostel roll call" schoolId={school.id} schoolName={school.displayName}>
    <p className="lead">Record manual attendance for this exact room, without learner names or live location information. These records do not send messages or track anyone.</p>
    <p className={styles.instructions}>Room reference: {room.room}.</p>
    <p>School date: <time dateTime={caps.schoolToday}>{caps.schoolToday}</time> · {caps.timezone}.</p>
    {school.permissions.includes(HOSTEL_READ)&&<p><a href={hostelInventoryPath(school.id,[room.building,room.room])}>Back to room inventory</a></p>}
    {grants.canRead&&<nav className="workspace-tools" aria-label="Exact room attendance views">
      <a className="button secondary" href={base} aria-current={!mode?'page':undefined}>Current roll call</a>
      <a className="button secondary" href={roomRollCallPath(room,{mode:'history'})} aria-current={mode?'page':undefined}>Recorded history</a>
    </nav>}
    {grants.canManage&&!grants.canRead&&<section className={'panel '+styles.panel} aria-label="Known exact allocation">
      <h2>Record a known allocation</h2>
      <p>You cannot open room rosters or past marks with this permission. Use only an exact allocation identifier already provided for this room.</p>
      <MarkHostelAttendanceForm scope={room} guided={null} schoolDay={caps.schoolToday} operationId={randomUUID()}/>
    </section>}
    {grants.canRead&&!mode&&<section className={'panel '+styles.panel} aria-label="Current occupied beds">
      <h2>Current roll call by bed</h2>
      <p>The list contains only current allocations. A previous mark stays where it was recorded if a resident transfers.</p>
      {roster===null?<div>
        <p role="status">Could not verify the current roll call for this room.</p>
        <a className="button secondary" href={roomRollCallPath(room,{after})}>Retry this roll-call page</a>
      </div>:roster.length?<ul className={styles.items}>{roster.slice(0,HOSTEL_ATTENDANCE_PAGE).map(row=><li className={styles.item} key={row.allocationId}>
        <h3>Bed {row.bedCode}</h3><p>{HOSTEL_ATTENDANCE_LABELS[row.status]}</p>
        {row.status==='MARKED_ELSEWHERE'&&<p>No new mark is available here today. The original room, bed and result are not shown.</p>}
        {grants.canManage&&row.status==='UNMARKED'&&<MarkHostelAttendanceForm scope={room} guided={{allocationId:row.allocationId,bedCode:row.bedCode,after}}
          schoolDay={caps.schoolToday} operationId={randomUUID()}/>}
      </li>)}</ul>:<p>No current allocations on this page.</p>}
    </section>}
    {grants.canRead&&mode&&<section className={'panel '+styles.panel} aria-label="Recorded attendance only">
      <h2>Recorded marks for a school date</h2>
      <p>History contains recorded marks only, not a historical occupancy list.</p>
      <form method="get" action={base} className={styles.form} aria-label="Filter recorded hostel attendance">
        <input type="hidden" name="mode" value="history"/>
        <label>School-local date<input name="day" type="date" min={caps.earliestDay} max={caps.schoolToday} required
          defaultValue={allowedRollCallDay(day,caps)?day:caps.schoolToday}/></label>
        <div><button className="button secondary" type="submit">Show recorded marks</button></div>
      </form>
      {unverified?<div>
        <p role="status">Could not verify the recorded marks for this room and date.</p>
        <a className="button secondary" href={roomRollCallPath(room,{mode,day,after})}>Retry this history page</a>
      </div>:history===null?<p role="alert">Choose a school-local date from {caps.earliestDay} to {caps.schoolToday}, inclusive.</p>:
        history.length?<ul className={styles.items}>{history.slice(0,HOSTEL_ATTENDANCE_PAGE).map(row=><li className={styles.item} key={row.id}>
          <h3>Bed {row.bedCode}</h3><p>{HOSTEL_ATTENDANCE_LABELS[row.status]}</p>
          <p>Recorded <time dateTime={row.recordedAt}>{format.format(new Date(row.recordedAt))}</time> (school local).</p>
        </li>)}</ul>:after?<p>No further recorded marks appear on this page. Use the first page to review the room and date again.</p>:
        <p>No marks were recorded for this room on {day}.</p>}
    </section>}
    {grants.canRead&&!unverified&&(mode||roster!==null)&&(after||next)&&<nav className="pagination" aria-label="Exact room attendance pages">
      {after&&<a href={roomRollCallPath(room,mode?{mode,day}:undefined)}>First page</a>}
      {next&&<a href={roomRollCallPath(room,mode?{mode,day,after:next}:{after:next})}>Next page</a>}
    </nav>}
  </HomeworkFrame>;
}
