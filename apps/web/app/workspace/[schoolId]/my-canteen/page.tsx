import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView,signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { calendarDay } from '../../../../lib/calendar-event-contracts';
import { getMemberCanteenCaps,getPublishedCanteenMenu,getPublishedCanteenMenus,UnverifiedPublishedMenu } from '../../../../lib/member-canteen-api';
import { MEMBER_CANTEEN_PAGE,canteenBounds,canteenQuery,canteenRange,canteenRangeAllowed,canteenSelectionQuery,canteenTodayQuery,memberCanteenUrl,type CanteenChoice } from '../../../../lib/member-canteen-contracts';
import { openMemberCanteen,sealMemberCanteen } from '../../../../lib/member-canteen-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import styles from './canteen.module.css';

// The native same-origin Sign out form needs Origin; never send a cross-origin referrer.
export const metadata:Metadata={
  title:'School canteen menus',robots:{index:false,follow:false},referrer:'same-origin',formatDetection:{telephone:false,address:false,email:false},
};
export const dynamic='force-dynamic';
function temporarilyUnverified(error:unknown){
  return error instanceof UnverifiedPublishedMenu||error instanceof TypeError||
    (error instanceof DOMException&&error.name==='TimeoutError')||
    (error instanceof ApiError&&[502,503,504].includes(error.status));
}

export default async function MemberCanteen({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await searchParams;
  const query=canteenQuery.safeParse(raw);
  if(!query.success&&Object.keys(raw).some((name)=>name!=='from'&&name!=='to'))notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  const capability=await academicView(getMemberCanteenCaps(token,school.id));
  if(!capability.enabled||!capability.schoolToday)notFound();
  const today=capability.schoolToday;
  const addressed=canteenSelectionQuery.safeParse(raw);
  const input=addressed.success?addressed.data.selection:undefined;
  const view=input?await openMemberCanteen(key(),token,school.id,input):null;
  if(input&&!view)notFound();
  const explicit=canteenRange.safeParse(raw);
  const todayRequested=canteenTodayQuery.safeParse(raw).success;
  const range=view?.range??(todayRequested?{from:today,to:today}:explicit.success?explicit.data:null);
  const requestList=view?.kind==='list'||explicit.success||todayRequested;
  const validRange=range&&canteenRangeAllowed(range,today);
  if(view?.kind==='detail'&&!canteenRangeAllowed({from:view.servingOn,to:view.servingOn},today))notFound();

  const [observation,detail]=await Promise.all([
    requestList&&validRange&&range?academicView(getPublishedCanteenMenus(token,school.id,range,view?.kind==='list'?view.after:undefined).catch((error:unknown)=>{
      if(error instanceof ApiError&&error.status===400)return 'range-changed' as const;
      if(temporarilyUnverified(error))return null;
      throw error;
    })):[],
    view?.kind==='detail'?academicView(getPublishedCanteenMenu(token,school.id,view.menu,view.servingOn).catch((error:unknown)=>{
      if(temporarilyUnverified(error))return null;
      throw error;
    })):null,
  ]);
  const items=observation==='range-changed'?null:observation;
  const detailUnverified=view?.kind==='detail'&&detail===null;
  const listUnverified=observation===null;
  const rows=items?.slice(0,MEMBER_CANTEEN_PAGE)??[];
  const after=view?.kind==='list'?view.after:undefined;
  const link=async(choice:CanteenChoice)=>memberCanteenUrl(school.id,await sealMemberCanteen(key(),token,school.id,choice));
  // The list's oldest date can age out at school midnight while the exact
  // verified menu remains in range. Its old list cursor does not fit a day-only list.
  const backChoice:CanteenChoice|null=view?.kind==='detail'
    ? validRange ? {kind:'list',range:view.range,after:view.listAfter}
      : {kind:'list',range:{from:view.servingOn,to:view.servingOn}}
    : null;
  const [entries,first,next,back]=await Promise.all([
    range?Promise.all(rows.map(async({id,categoryLabel,servingOn,startsAt,endsAt,timezone})=>({categoryLabel,servingOn,startsAt,endsAt,timezone,
      href:await link({kind:'detail',range,menu:id,servingOn,listAfter:after})}))):[],
    range&&after?link({kind:'list',range}):null,
    range&&items&&items.length>rows.length?link({kind:'list',range,after:rows.at(-1)!.id}):null,
    backChoice?link(backChoice):null,
  ]);
  const invalid=!query.success||(requestList&&!validRange)||observation==='range-changed';
  const root=memberCanteenUrl(school.id);
  const retry=detailUnverified||listUnverified
    ? input?memberCanteenUrl(school.id,input):range?root+'?'+new URLSearchParams(range):null
    : null;
  const {min,max}=canteenBounds(today);
  // Keep individually valid form inputs when the pair needs correction,
  // without treating either input as authority for a menu read.
  const correctedInput=(value:unknown)=>{
    const parsed=calendarDay.safeParse(value);
    return parsed.success&&parsed.data>=min&&parsed.data<=max?parsed.data:undefined;
  };
  const formDates=!query.success||(!view&&range&&!validRange)
    ? {from:correctedInput(raw.from),to:correctedInput(raw.to)} : range;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="School canteen menus">
    <RevalidatePrivatePage/>
    <div className={styles.canteen}>
      <section className="panel" aria-labelledby="canteen-disclaimer">
        <h2 id="canteen-disclaimer">Menu information only</h2>
        <p>{detail?.disclaimer??capability.disclaimer}</p>
        <p>This is not allergy, dietary or health guidance. There are no orders or prices here.</p>
      </section>
      <section className="panel" aria-labelledby="canteen-range"><h2 id="canteen-range">Choose serving dates</h2>
        <form action={root} method="get" className={styles.dates} aria-label="Choose canteen serving dates">
          <label>First serving date<input type="date" name="from" min={min} max={max} defaultValue={formDates?.from} required/></label>
          <label>Last serving date<input type="date" name="to" min={min} max={max} defaultValue={formDates?.to} required/></label>
          <button type="submit" className="button">Show published menus</button>
        </form>
        <p>Choose up to 31 school-local days, between <time dateTime={min}>{min}</time> and <time dateTime={max}>{max}</time>.
          School today: <time dateTime={today}>{today}</time>.</p>
        {!todayRequested&&<p><a className="button secondary" href={root+'?today=1'}>Show today’s menus</a></p>}
        {invalid&&<p role="alert" className="alert">Choose two in-range dates in order, no more than 31 days inclusive.</p>}
      </section>
      {requestList&&validRange&&items!==null&&range&&<section className="panel" aria-labelledby="canteen-results">
        <h2 id="canteen-results">Published canteen menus</h2><p><time dateTime={range.from}>{range.from}</time> to <time dateTime={range.to}>{range.to}</time></p>
        {entries.length?<ul className="academic-list">{[...entries].sort((a,b)=>a.servingOn.localeCompare(b.servingOn)||a.startsAt.localeCompare(b.startsAt)).map((item)=>
          <li key={item.href}><div><a href={item.href}>{item.categoryLabel} · {item.servingOn}</a>
            <p><time dateTime={item.startsAt}>{item.startsAt}</time> to <time dateTime={item.endsAt}>{item.endsAt}</time> ({item.timezone})</p></div></li>)}</ul>:
          <p>No menus are published on this page.</p>}
        {(first||next)&&<nav className="pagination" aria-label="Canteen menu pages">
          {first&&<a href={first}>First page</a>}{next&&<a href={next}>Next page</a>}
        </nav>}
      </section>}
      {retry&&<section className="panel" aria-labelledby="canteen-publication-unverified">
        <h2 id="canteen-publication-unverified">Current published {detailUnverified?'menu':'menus'} could not be verified</h2>
        <p role="status">No menu contents or availability are confirmed by this check.</p>
        <p><a className="button secondary" href={retry}>{detailUnverified?'Check this exact menu again':'Check these serving dates again'}</a></p>
        {detailUnverified&&back&&<p><a href={back}>{validRange?'Back to published menus':'Back to menus for this serving date'}</a></p>}
      </section>}
      {detail&&<section className="panel" aria-labelledby="exact-published-menu">
        <h2 id="exact-published-menu">{detail.categoryLabel} menu</h2>
        <dl><dt>Service date</dt><dd><time dateTime={detail.servingOn}>{detail.servingOn}</time></dd>
          <dt>Original serving times</dt><dd><time dateTime={detail.startsAt}>{detail.startsAt}</time> to <time dateTime={detail.endsAt}>{detail.endsAt}</time> ({detail.timezone})</dd></dl>
        <h3>Listed foods</h3><ul className={styles.foods}>{detail.foods.map((label,index)=><li key={index}>{label}</li>)}</ul>
        {back&&<p><a href={back}>{validRange?'Back to published menus':'Back to menus for this serving date'}</a></p>}
      </section>}
    </div>
  </HomeworkFrame>;
}
