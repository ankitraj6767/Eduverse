import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {ApiError} from '../../../../../lib/api';
import {academicView} from '../../../../../lib/academic-view';
import {checkActiveHostelCapacity,exactHostelInventory,HostelCapacityUnavailable,listHostelInventory} from '../../../../../lib/hostel-inventory-api';
import {HOSTEL_PAGE,hostelId,hostelInventoryPath,hostelKinds,hostelPathParts,hostelView,type HostelRecord} from '../../../../../lib/hostel-inventory-contracts';
import {roomRollCallCapability} from '../../../../../lib/hostel-attendance-api';
import {HOSTEL_ATTENDANCE_GRANTS,rollCallGrants,roomRollCallPath} from '../../../../../lib/hostel-attendance-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffHostelAccess} from '../access';
import {HostelInventoryForm} from '../forms';

export const dynamic='force-dynamic';
export const metadata:Metadata={title:'Hostel inventory',robots:{index:false,follow:false}};
const labelOf=(row:HostelRecord)=>'label' in row?row.label:'Bed '+row.code;

export default async function Inventory({params,searchParams}:{
  params:Promise<{schoolId:string;inventoryPath?:string[]}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const {schoolId,inventoryPath}=await params;
  const query=await searchParams;
  const parts=hostelPathParts.safeParse(inventoryPath??[]),view=hostelView.safeParse(query);
  const returnCursor=hostelId.optional().safeParse(query.returnAfter);
  if(!parts.success||!view.success||!returnCursor.success||
    (returnCursor.data&&view.data.capacity!=='check'))notFound();
  const {school,token,canRead,canManage}=await staffHostelAccess(schoolId);
  const path=parts.data,{after,includeInactive}=view.data;
  if((includeInactive&&(!canRead||!canManage))||(!canRead&&(path.length||after))||(path.length===3&&after))notFound();
  const reviewing=view.data.capacity==='check';
  if(reviewing&&(!canRead||path.length!==2||includeInactive||after))notFound();
  const readOptions={includeInactive};
  const chain:HostelRecord[]=[];
  for(let level=1;level<=path.length;level++)
    chain.push(await academicView(exactHostelInventory(token,school.id,path.slice(0,level),includeInactive)));
  const current=chain.at(-1);
  // A return cursor restores only the bed register page, never the bounded count query.
  const returnAfter=reviewing?returnCursor.data:after;
  const reviewLink=hostelInventoryPath(school.id,path)+'?'+new URLSearchParams({
    capacity:'check',...(returnAfter?{returnAfter}:{}),
  });
  if(reviewing){
    if(!current||!('capacity' in current)||!chain.every(row=>row.active))notFound();
    const check=await academicView(checkActiveHostelCapacity(token,school.id,[path[0],path[1]],current).catch((error:unknown)=>{
      if(error instanceof HostelCapacityUnavailable||
         (error instanceof ApiError&&[502,503,504].includes(error.status))||
         (error instanceof DOMException&&error.name==='TimeoutError'))return null;
      throw error;
    }));
    const roomLink=hostelInventoryPath(school.id,path,{after:returnAfter});
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Active bed capacity review" caption="Private staff inventory">
      <section className="panel" aria-labelledby="active-bed-capacity">
        <h2 id="active-bed-capacity">{current.label}</h2>
        {check?<dl>
          <dt>Configured room capacity</dt><dd>{check.configured}</dd>
          <dt>Active bed records at this check</dt><dd>{check.active}</dd>
          <dt>Remaining capacity for bed records</dt><dd>{check.remaining}</dd>
        </dl>:<p role="alert">The active bed count could not be confirmed for this room. Check the same room again.</p>}
        <p>This counts inventory records, not vacancies or occupied beds. The register can change after this check.</p>
        <p><a href={reviewLink}>Recheck this room capacity</a> · <a href={roomLink}>Back to this room</a></p>
      </section>
    </HomeworkFrame>;
  }
  const childKind=hostelKinds[path.length],kind=hostelKinds[path.length-1];
  const all=canRead&&childKind?await academicView(listHostelInventory(token,school.id,path,view.data)):[];
  const rows=all.slice(0,HOSTEL_PAGE), next=all.length>HOSTEL_PAGE&&rows.at(-1)?.id;
  const activeParents=chain.slice(0,-1).every(row=>row.active),activeChain=chain.every(row=>row.active);
  const canReviewHiddenHere=includeInactive&&Boolean(current)&&!activeChain;
  const href=(ids:string[]=[],activeView=includeInactive)=>hostelInventoryPath(school.id,ids,{includeInactive:activeView});
  const roomScope=path.length===2?{school:school.id,building:path[0],room:path[1]}:null;
  const roomAttendanceLink=roomScope&&HOSTEL_ATTENDANCE_GRANTS.some(grant=>school.permissions.includes(grant))&&
    await roomRollCallCapability(token,roomScope).then(caps=>{
      const grants=rollCallGrants(school.permissions,caps);
      return grants.canRead||grants.canManage?roomRollCallPath(roomScope):null;
    }).catch(()=>null);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Hostel inventory" caption="Private staff inventory">
    <p className="lead">Manage physical buildings, rooms and beds. Do not enter names or other personal details.</p>
    {!canRead&&<p>You can add a building. Your current access does not include browsing existing inventory.</p>}
    {canRead&&<>
      {chain.length>0&&<nav className="pagination" aria-label="Hostel inventory location">
        <a href={href()}>All buildings</a>
        {chain.slice(0,-1).map((row,index)=><a key={row.id} href={href(path.slice(0,index+1))}>{labelOf(row)}</a>)}
      </nav>}
      {canManage&&<p>{includeInactive?<a href={href(canReviewHiddenHere?[]:path,false)}>Show active inventory only</a>:
        <a href={href(path,true)}>Review inactive inventory</a>}</p>}
      {includeInactive&&<p>Review view includes inactive records and records hidden under inactive ancestors.</p>}
      {current&&<section className={'panel '+styles.panel} aria-label="Exact inventory details">
        <h2>{labelOf(current)}</h2>
        <p>Code {current.code} · {current.active?'Active':'Inactive'}{!activeParents?' · Hidden by inactive parent':''}</p>
        {'floorLabel' in current&&<p>Floor: {current.floorLabel} · Bed capacity: {current.capacity}</p>}
        {'capacity' in current&&activeChain&&!includeInactive&&<p>
          <a className="button secondary" href={reviewLink}>Check active bed capacity</a>
        </p>}
        {roomAttendanceLink&&<p><a className="button secondary" href={roomAttendanceLink}>Open exact room attendance</a></p>}
        {!activeParents&&<p>Reactivate the parent inventory before editing this {kind}.</p>}
      </section>}
      {childKind&&<section className={'panel '+styles.panel} aria-labelledby="hostel-children">
        <h2 id="hostel-children">{childKind==='building'?'Buildings':childKind==='room'?'Rooms':'Beds'}</h2>
        {rows.length?<ul className={styles.items}>{rows.map(row=><li key={row.id} className={styles.item}>
          <h3><a href={href([...path,row.id])}>{labelOf(row)}</a></h3>
          <p>{row.code} · {row.active?'Active':'Inactive'}{'floorLabel' in row?' · Floor: '+row.floorLabel+' · Bed capacity: '+row.capacity:''}</p>
        </li>)}</ul>:<p>No {childKind}s in this view.</p>}
        {(after||next)&&<nav className="pagination" aria-label="Hostel inventory pages">
          {after&&<a href={href(path)}>First page</a>}
          {next&&<a href={hostelInventoryPath(school.id,path,{...readOptions,after:next})}>Next page</a>}
        </nav>}
      </section>}
      {canManage&&current&&activeParents&&kind&&<HostelInventoryForm key={current.id+':'+current.revision} school={school.id} parts={path} kind={kind} row={current} includeInactive={includeInactive}/>}
    </>}
    {canManage&&activeChain&&childKind&&<HostelInventoryForm school={school.id} parts={path} kind={childKind} includeInactive={includeInactive}/>}
  </HomeworkFrame>;
}
