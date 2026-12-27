import {randomUUID} from 'node:crypto';
import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {key,sessionToken} from '../../../../lib/auth';
import {memberships} from '../../../../lib/api';
import {proveCurrentOwnFollowUpRead} from '../../../../lib/operational-follow-ups-read';
import {getOwnFollowUpCapability,listOwnFollowUps,readExactOwnFollowUp} from '../../../../lib/operational-follow-ups-api';
import {STAFF_FOLLOWUPS_OWN,currentFollowUpListOrigin,followUpLabels,followUpPriorityLabels,followUpQuery,followUpState,followUpStateLabels,
  followUpTerminal,ownFollowUpsPath,selectFollowUpPage,type FollowUpListOrigin,type FollowUpSelection} from '../../../../lib/operational-follow-ups-contracts';
import {openOwnFollowUp,sealOwnFollowUp} from '../../../../lib/operational-follow-ups-ticket';
import {HomeworkFrame} from '../homework/frame';
import {RevalidatePrivatePage} from '../my-report-cards/print-controls';
import {ChangeFollowUpReview,CreateFollowUpReview} from './review';
import styles from './follow-ups.module.css';

export const metadata:Metadata={title:'My operational follow-ups',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function MyOperationalFollowUps({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=followUpQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(STAFF_FOLLOWUPS_OWN))notFound();
  const picked:FollowUpSelection|null=query.data.selection?await openOwnFollowUp(key(),token,school.id,query.data.selection):{screen:'list',state:'OPEN'};
  const reading=picked?.screen==='list'||picked?.screen==='detail';
  // Whole, bounded capability for all list and exact detail views.
  const capability=await academicView(getOwnFollowUpCapability(token,school.id,reading));
  if(!picked||picked.screen==='create-review'||picked.screen==='transition-review')notFound();
  const sign=(choice:FollowUpSelection)=>sealOwnFollowUp(key(),token,school.id,choice);
  const link=async(choice:FollowUpSelection)=>ownFollowUpsPath(school.id,await sign(choice));
  const root=ownFollowUpsPath(school.id);
  const menu=await Promise.all(followUpState.options.map(async(state)=>({state,url:state==='OPEN'?root:await link({screen:'list',state})})));
  const createLink=await link({screen:'new'});
  const dueHome:FollowUpListOrigin={state:'OPEN',due:{schoolToday:capability.schoolToday,timezone:capability.timezone}};
  const origin=picked.screen==='list'?currentFollowUpListOrigin(
    {state:picked.state,after:picked.after,due:picked.due},capability):null;
  if(picked.screen==='list'&&!origin)notFound();
  const detailOrigin=picked.screen==='detail'&&picked.fromList?currentFollowUpListOrigin(picked.fromList,capability):null;
  if(picked.screen==='detail'&&picked.fromList&&!detailOrigin)notFound();
  const dueLink=await link({screen:'list',...dueHome});
  const rows=origin?await academicView(listOwnFollowUps(token,school.id,origin.state,origin.after,true)):null;
  const page=origin&&rows?selectFollowUpPage(rows,origin):null;
  const links=origin&&page?await Promise.all(page.items.map(async(item)=>({
    item,url:await link({screen:'detail',id:item.id,fromList:origin}),
  }))):[];
  const next=origin&&page?.after?await link({screen:'list',...origin,after:page.after}):null;
  const exact=picked.screen==='detail'?await academicView(readExactOwnFollowUp(token,school.id,picked.id,true)):null;
  const returnToList=exact&&detailOrigin?await link({screen:'list',...detailOrigin}):null;
  const draft=picked.screen==='new'?await sign({screen:'create-review',operationId:randomUUID(),capability}):null;
  const controls=exact?.state==='OPEN'&&exact.revision===1?await Promise.all(followUpTerminal.options.map(async(state)=>({
    state,ticket:await sign({screen:'transition-review',id:exact.id,change:{expectedRevision:1,state}}),
  }))):[];
  const back=picked.screen==='detail'&&query.data.selection?ownFollowUpsPath(school.id,query.data.selection):root;

  if(reading&&!await proveCurrentOwnFollowUpRead(token,school.id,capability,{
    session:sessionToken,memberships:current=>memberships(current,{requireCompleteResponse:true}),
    capability:(current,id)=>getOwnFollowUpCapability(current,id,true),
  }))notFound();

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="My operational follow-ups">
    <RevalidatePrivatePage/>
    <p>Keep a private list of routine school follow-ups. No names, free text, messages or reminders are collected or sent. List state is not evidence of physical work.</p>
    <nav aria-label="My follow-up options" className={styles.options}>
      {menu.map(({state,url})=><a className="button secondary" key={state} href={url}
        aria-current={origin&&!origin.due&&origin.state===state?'page':undefined}>{followUpStateLabels[state]} items</a>)}
      <a className="button secondary" href={dueLink} aria-current={origin?.due?'page':undefined}>Due today and overdue</a>
      <a className="button secondary" href={createLink} aria-current={picked.screen==='new'?'page':undefined}>New follow-up</a>
    </nav>
    {origin&&<section className="panel" aria-labelledby="own-follow-ups">
      <h2 id="own-follow-ups">{origin.due?'Due today and overdue':followUpStateLabels[origin.state]+' follow-ups'}</h2>
      {origin.due&&<p>Open items due on or before <time dateTime={origin.due.schoolToday}>{origin.due.schoolToday}</time> ({origin.due.timezone}).</p>}
      {links.length?<ul className={styles.records} role="list">{links.map(({item,url})=><li key={url}>
        <div><a href={url}>{followUpLabels[item.kind]}</a>
          <p>Due <time dateTime={item.dueOn}>{item.dueOn}</time> · {followUpPriorityLabels[item.priority]} priority</p></div>
        <span>{followUpStateLabels[item.state]}</span>
      </li>)}</ul>:<p>{origin.due?'No open follow-ups are due on this page.':'No follow-ups are available on this page.'}</p>}
      {(origin.after||next)&&<nav aria-label="Own follow-up pages" className="pagination">
        {origin.after&&<a href={origin.due?dueLink:(menu.find(({state})=>state===origin.state)?.url??root)}>First page</a>}
        {next&&<a href={next}>Next page</a>}
      </nav>}
    </section>}
    {draft&&<CreateFollowUpReview school={school.id} ticket={draft} capability={capability} back={root}/>}
    {exact&&<section className="panel" aria-labelledby="exact-own-follow-up">
      <h2 id="exact-own-follow-up">Exact follow-up</h2>
      {returnToList&&<p><a href={returnToList}>Back to this follow-up list</a></p>}
      <dl className={styles.metadata}>
        <div><dt>Kind</dt><dd>{followUpLabels[exact.kind]}</dd></div>
        <div><dt>Priority</dt><dd>{followUpPriorityLabels[exact.priority]}</dd></div>
        <div><dt>School due date</dt><dd><time dateTime={exact.dueOn}>{exact.dueOn}</time> ({exact.timezone})</dd></div>
        <div><dt>List state</dt><dd>{followUpStateLabels[exact.state]}</dd></div>
      </dl>
      {exact.state!=='OPEN'&&<p>This list state is final for this item. It is not a certification or work record.</p>}
    </section>}
    {controls.length>0&&<ChangeFollowUpReview school={school.id} options={controls} back={back}/>}
  </HomeworkFrame>;
}
