import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView,signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { getTeacherSubstitutionCapabilities } from '../../../../lib/teacher-substitution-capability-api';
import { getExactOwnConfirmedCover,getOwnCoverPeriodSelections,getOwnCoverProfile,UnverifiedOwnCoverPage } from '../../../../lib/my-timetable-cover-api';
import { MY_COVER_PAGE,coverAddress,coverBounds,coverDay,coverQuery,coverRange,coverRangeAllowed,myCoverUrl,type CoverChoice } from '../../../../lib/my-timetable-cover-contracts';
import { openOwnCover,sealOwnCover } from '../../../../lib/my-timetable-cover-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { CoverPreferenceConfirmation } from './confirmation';
import styles from './cover.module.css';

export const metadata:Metadata={title:'My timetable cover',robots:{index:false,follow:false},referrer:'no-referrer',
  formatDetection:{telephone:false,address:false,email:false}};
export const dynamic='force-dynamic';

const unavailableCoverPage=Symbol('unavailable cover page');
function temporaryCoverRead(cause:unknown){
  return cause instanceof UnverifiedOwnCoverPage ||
    (cause instanceof ApiError&&[429,502,503,504].includes(cause.status)) ||
    (cause instanceof DOMException&&cause.name==='TimeoutError') ||
    (cause instanceof TypeError&&cause.message==='fetch failed');
}

export default async function MyCover({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await searchParams;
  const query=coverQuery.safeParse(raw);
  if(!query.success&&Object.keys(raw).some((name)=>name!=='from'&&name!=='to')&&
      !(Object.keys(raw).length===1&&Object.hasOwn(raw,'on')))notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  const input=coverAddress.safeParse(raw);
  const view=input.success?await openOwnCover(key(),token,school.id,input.data.selection):null;
  if(input.success&&(!view||view.kind==='confirm'))notFound();
  if(view?.kind==='point'){
    // This branch never asks for a list or prepares a preference action.
    const exact=await academicView(getExactOwnConfirmedCover(token,school.id,view.locator).catch((error:unknown)=>{
      if(error instanceof ApiError&&(error.status===401||error.status===403))throw error;
      return null;
    }));
    const back=view.returnTo ? myCoverUrl(school.id,await sealOwnCover(key(),token,school.id,{
      kind:'overlay',...view.returnTo,
    })) : myCoverUrl(school.id);
    return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Verify confirmed cover">
      <RevalidatePrivatePage/>
      <section className="panel" aria-labelledby="cover-point">
        <h2 id="cover-point">Selected cover</h2>
        {exact?<><p>This exact confirmed assignment is currently available to you.</p>
          <p><strong>{exact.subjectLabel}</strong> · {exact.classLabel}</p>
          <p><time dateTime={exact.coverOn}>{exact.coverOn}</time> · <time dateTime={exact.startsAt}>{exact.startsAt}</time> to{' '}
            <time dateTime={exact.endsAt}>{exact.endsAt}</time> ({exact.timezone})</p></>:
          <p role="status">This exact assignment could not be verified. No change has been made.</p>}
        <a href={back}>{view.returnTo?'Back to the chosen cover dates':'Back to my timetable cover'}</a>
      </section>
    </HomeworkFrame>;
  }
  const caps=await academicView(getTeacherSubstitutionCapabilities(token,school.id));
  if(!caps.canCover)notFound();
  const profile=await academicView(getOwnCoverProfile(token,school.id));
  const window=coverRange.safeParse(raw);
  const single=coverDay.safeParse(raw);
  const range=view?.kind==='overlay'?view.range:window.success?window.data:
    single.success?{from:single.data.on,to:single.data.on}:null;
  const after=view?.kind==='overlay'?view.after:undefined;
  const valid=range&&coverRangeAllowed(range,caps.schoolToday);
  const overlay=profile.enabled&&valid&&range?await academicView(getOwnCoverPeriodSelections(token,school.id,range,after).catch((error:unknown):null|typeof unavailableCoverPage=>{
    if(error instanceof ApiError&&error.status===400)return null;
    if(temporaryCoverRead(error))return unavailableCoverPage;
    throw error;
  })):[];
  const rows=overlay===unavailableCoverPage?null:overlay;
  const sign=(choice:CoverChoice)=>sealOwnCover(key(),token,school.id,choice);
  const link=async(choice:CoverChoice)=>myCoverUrl(school.id,await sign(choice));
  const page=await Promise.all((rows?.slice(0,MY_COVER_PAGE)??[]).map(async({row,locator})=>({
    row,check:locator&&range?await link({kind:'point',locator,returnTo:{range,after}}):null,
  })));
  const [preference,confirmation,first,next,retry]=await Promise.all([
    link({kind:'preference',desired:!profile.enabled}),
    view?.kind==='preference'&&view.desired!==profile.enabled
      ?sign({kind:'confirm',expectedId:profile.id,expectedEnabled:profile.enabled,desired:view.desired}):null,
    range&&after?link({kind:'overlay',range}):null,
    range&&rows&&rows.length>page.length?link({kind:'overlay',range,after:page.at(-1)!.row.id}):null,
    range&&overlay===unavailableCoverPage?link({kind:'overlay',range,after}):null,
  ]);
  const root=myCoverUrl(school.id);
  const bounds=coverBounds(caps.schoolToday);
  const invalid=!query.success||(range!==null&&!valid)||overlay===null;
  const choosingOneDay=Object.hasOwn(raw,'on');

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="My timetable cover">
    <RevalidatePrivatePage/>
    <div className={styles.cover}>
      <p className="lead">Manage your willingness to be considered for classroom cover and view your own confirmed dated assignments.</p>
      <section className="panel" aria-labelledby="cover-preference"><h2 id="cover-preference">Cover preference</h2>
        <p>{profile.enabled?'Opted in for consideration.':'Not opted in for consideration.'}</p>
        <p>Opting in lets authorized scheduling staff consider you for eligible coverage. It is not a commitment to be available.</p>
        <p>Opting out stops new consideration and hides this overlay; it does not cancel an existing confirmed assignment.</p>
        <a className="button secondary" href={preference}>{profile.enabled?'Review opting out':'Review opting in'}</a>
      </section>
      {view?.kind==='preference'?<section className="panel" aria-labelledby="cover-review"><h2 id="cover-review">
        {view.desired?'Review cover opt-in':'Review cover opt-out'}</h2>
        <p>This choice only applies to {school.displayName}. It does not change attendance or send a message.</p>
        {confirmation?<CoverPreferenceConfirmation key={confirmation} school={school.id} selection={confirmation} desired={view.desired} home={root}/>:
          <p>This preference changed. <a href={root}>Check your current setting</a>.</p>}
      </section>:profile.enabled?<section className="panel" aria-labelledby="cover-range"><h2 id="cover-range">Choose cover dates</h2>
        <form action={root} method="get" className={styles.dates} aria-label="Choose a single school-local cover date">
          <label>School date<input name="on" type="date" min={bounds.min} max={bounds.max} required
            defaultValue={range&&range.from===range.to&&valid?range.from:undefined}
            aria-invalid={choosingOneDay&&invalid||undefined} aria-describedby={choosingOneDay&&invalid?'cover-date-error':undefined}/></label>
          <button className="button secondary" type="submit">Show cover for this date</button>
        </form>
        <form action={root} method="get" className={styles.dates} aria-label="Choose school-local cover dates">
          <label>First date<input name="from" type="date" min={bounds.min} max={bounds.max} required defaultValue={range?.from}/></label>
          <label>Last date<input name="to" type="date" min={bounds.min} max={bounds.max} required defaultValue={range?.to}/></label>
          <button className="button" type="submit">Show my confirmed cover</button>
        </form>
        <p>Choose up to 31 school-local days between <time dateTime={bounds.min}>{bounds.min}</time> and <time dateTime={bounds.max}>{bounds.max}</time>.</p>
        {invalid&&<p id="cover-date-error" role="alert" className="alert">{choosingOneDay?'Choose one school date within the allowed window.':'Choose two in-range dates in order, no more than 31 days inclusive.'}</p>}
      </section>:<p>The confirmed cover overlay is not shown when your preference is off.</p>}
      {retry&&<section className="panel" aria-labelledby="cover-overlay-retry">
        <h2 id="cover-overlay-retry">Confirmed cover could not be checked</h2>
        <p role="status">The selected dates and page have not changed. Checking again does not change your cover preference.</p>
        <a href={retry}>Check these cover results again</a>
      </section>}
      {profile.enabled&&valid&&range&&rows!==null&&<section className="panel" aria-labelledby="cover-overlay">
        <h2 id="cover-overlay">My confirmed cover</h2>
        <p>Only currently authorized assignments are shown. The dates and times are the original school-local occurrence.</p>
        {page.length?<ul className="academic-list">{[...page].sort((a,b)=>a.row.coverOn.localeCompare(b.row.coverOn)||a.row.startsAt.localeCompare(b.row.startsAt)).map(({row,check},index)=>
          <li key={index}><div><strong>{row.subjectLabel}</strong><p>{row.classLabel}</p>
            <p><time dateTime={row.coverOn}>{row.coverOn}</time> · <time dateTime={row.startsAt}>{row.startsAt}</time> to{' '}
              <time dateTime={row.endsAt}>{row.endsAt}</time> ({row.timezone})</p>
            {check&&<a href={check}>Verify this cover</a>}</div></li>)}</ul>:
          <p>No confirmed cover is available for this window.</p>}
        {(first||next)&&<nav className="pagination" aria-label="Cover pages">
          {first&&<a href={first}>First page</a>}{next&&<a href={next}>Next page</a>}
        </nav>}
      </section>}
    </div>
  </HomeworkFrame>;
}
