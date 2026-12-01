import {randomUUID} from 'node:crypto';
import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {key} from '../../../../lib/auth';
import {getOwnFollowUpCapability,listOwnFollowUps,readExactOwnFollowUp} from '../../../../lib/operational-follow-ups-api';
import {FOLLOWUPS_PAGE,STAFF_FOLLOWUPS_OWN,followUpLabels,followUpPriorityLabels,followUpQuery,followUpState,followUpStateLabels,
  followUpTerminal,ownFollowUpsPath,type FollowUpSelection} from '../../../../lib/operational-follow-ups-contracts';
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
  const capability=await academicView(getOwnFollowUpCapability(token,school.id));
  const picked:FollowUpSelection|null=query.data.selection?await openOwnFollowUp(key(),token,school.id,query.data.selection):{screen:'list',state:'OPEN'};
  if(!picked||picked.screen==='create-review'||picked.screen==='transition-review')notFound();
  const sign=(choice:FollowUpSelection)=>sealOwnFollowUp(key(),token,school.id,choice);
  const link=async(choice:FollowUpSelection)=>ownFollowUpsPath(school.id,await sign(choice));
  const root=ownFollowUpsPath(school.id);
  const menu=await Promise.all(followUpState.options.map(async(state)=>({state,url:state==='OPEN'?root:await link({screen:'list',state})})));
  const createLink=await link({screen:'new'});
  const cursor=picked.screen==='list'?picked.after:undefined;
  const rows=picked.screen==='list'?await academicView(listOwnFollowUps(token,school.id,picked.state,cursor)):null;
  const clipped=rows?.slice(0,FOLLOWUPS_PAGE)??[];
  const links=picked.screen==='list'?await Promise.all(clipped.map(async(item)=>({
    item,url:await link({screen:'detail',id:item.id,fromList:{state:picked.state,after:cursor}}),
  }))):[];
  const tail=clipped.at(-1);
  const next=picked.screen==='list'&&rows&&rows.length>FOLLOWUPS_PAGE&&tail?await link({screen:'list',state:picked.state,
    after:{afterDueOn:tail.dueOn,afterId:tail.id}}):null;
  const exact=picked.screen==='detail'?await academicView(readExactOwnFollowUp(token,school.id,picked.id)):null;
  const returnToList=exact&&picked.screen==='detail'&&picked.fromList
    ? await link({screen:'list',...picked.fromList}) : null;
  const draft=picked.screen==='new'?await sign({screen:'create-review',operationId:randomUUID(),capability}):null;
  const controls=exact?.state==='OPEN'&&exact.revision===1?await Promise.all(followUpTerminal.options.map(async(state)=>({
    state,ticket:await sign({screen:'transition-review',id:exact.id,change:{expectedRevision:1,state}}),
  }))):[];
  const back=picked.screen==='detail'&&query.data.selection?ownFollowUpsPath(school.id,query.data.selection):root;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="My operational follow-ups">
    <RevalidatePrivatePage/>
    <p>Keep a private list of routine school follow-ups. No names, free text, messages or reminders are collected or sent. List state is not evidence of physical work.</p>
    <nav aria-label="My follow-up options" className={styles.options}>
      {menu.map(({state,url})=><a className="button secondary" key={state} href={url}
        aria-current={picked.screen==='list'&&picked.state===state?'page':undefined}>{followUpStateLabels[state]} items</a>)}
      <a className="button secondary" href={createLink} aria-current={picked.screen==='new'?'page':undefined}>New follow-up</a>
    </nav>
    {picked.screen==='list'&&<section className="panel" aria-labelledby="own-follow-ups">
      <h2 id="own-follow-ups">{followUpStateLabels[picked.state]} follow-ups</h2>
      {links.length?<ul className={styles.records} role="list">{links.map(({item,url})=><li key={url}>
        <div><a href={url}>{followUpLabels[item.kind]}</a>
          <p>Due <time dateTime={item.dueOn}>{item.dueOn}</time> · {followUpPriorityLabels[item.priority]} priority</p></div>
        <span>{followUpStateLabels[item.state]}</span>
      </li>)}</ul>:<p>No follow-ups are available on this page.</p>}
      {(cursor||next)&&<nav aria-label="Own follow-up pages" className="pagination">
        {cursor&&<a href={menu.find(({state})=>state===picked.state)?.url??root}>First page</a>}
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
