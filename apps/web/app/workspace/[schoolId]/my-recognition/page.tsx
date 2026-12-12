import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView,signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { linkedChildren } from '../../../../lib/guardian-api';
import { CHILD_PAGE_SIZE } from '../../../../lib/guardian-contracts';
import { getMemberRecognitionCaps,getMemberRecognitionDetail,getMemberRecognitionList } from '../../../../lib/member-recognition-api';
import { MEMBER_RECOGNITION_PAGE,memberRecognitionQuery,memberRecognitionUrl,recognitionKindLabel,
  type MemberRecognitionChoice } from '../../../../lib/member-recognition-contracts';
import { openMemberRecognition,sealMemberRecognition } from '../../../../lib/member-recognition-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import styles from './recognition.module.css';

export const metadata:Metadata={
  title:'Positive recognition',robots:{index:false,follow:false},referrer:'no-referrer',formatDetection:{telephone:false,address:false,email:false},
};
export const dynamic='force-dynamic';

const temporarilyUnavailable=(cause:unknown)=>
  (cause instanceof ApiError&&[502,503,504].includes(cause.status))||
  (cause instanceof DOMException&&cause.name==='TimeoutError');

export default async function MemberRecognition({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const input=memberRecognitionQuery.safeParse(await searchParams);
  if(!input.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  const caps=await academicView(getMemberRecognitionCaps(token,school.id));
  if(!caps.canReadSelf&&!caps.canReadLinkedChildren)notFound();
  const {selection}=input.data;
  const view=selection?await openMemberRecognition(key(),token,school.id,selection):null;
  if(selection&&!view)notFound();
  if(view?.owner.kind==='self'&&!caps.canReadSelf)notFound();
  if(view?.owner.kind==='child'){
    if(!caps.canReadLinkedChildren)notFound();
    const now=await academicView(linkedChildren(token,school.id,view.owner.childAfter,CHILD_PAGE_SIZE+1,
      {requireCompleteResponse:true}));
    const child=view.owner.child;
    if(!now.slice(0,CHILD_PAGE_SIZE).some(({studentId})=>studentId===child))notFound();
  }
  const link=async(choice:MemberRecognitionChoice)=>
    memberRecognitionUrl(school.id,await sealMemberRecognition(key(),token,school.id,choice));
  const root=memberRecognitionUrl(school.id), children='/workspace/'+school.id+'/my-children';
  const [own,list,detail]=await Promise.all([
    caps.canReadSelf?link({kind:'list',owner:{kind:'self'}}):null,
    view?.kind==='list'?academicView(getMemberRecognitionList(token,school.id,view.owner,view.after)).catch((cause:unknown)=>{
      if(temporarilyUnavailable(cause))return null;
      throw cause;
    }):[],
    view?.kind==='detail'?academicView(getMemberRecognitionDetail(token,school.id,view.owner,view.record)).catch((cause:unknown)=>{
      if(temporarilyUnavailable(cause))return null;
      throw cause;
    }):null,
  ]);
  const rows=list?.slice(0,MEMBER_RECOGNITION_PAGE)??[];
  const [entries,first,next,back]=await Promise.all([
    view?.kind==='list'?Promise.all(rows.map(async({id,title,kind,recordedOn,releasedOn})=>({title,kind,recordedOn,releasedOn,
      href:await link({kind:'detail',owner:view.owner,record:id,listAfter:view.after})}))):[],
    view?.kind==='list'&&list&&view.after?link({kind:'list',owner:view.owner}):null,
    view?.kind==='list'&&list&&list.length>rows.length?link({kind:'list',owner:view.owner,after:rows.at(-1)!.id}):null,
    view?.kind==='detail'?link({kind:'list',owner:view.owner,after:view.listAfter}):null,
  ]);
  const linked=view?.owner.kind==='child';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school portal" title="Positive recognition">
    <RevalidatePrivatePage/>
    <div className={styles.recognition}>
      <p className="lead">View positive achievements released by the school. These records are private and read-only.</p>
      {!view&&<section className="panel" aria-labelledby="recognition-options"><h2 id="recognition-options">Choose what to view</h2>
        <p className={styles.actions}>
          {own&&<a className="button secondary" href={own}>View my recognition</a>}
          {caps.canReadLinkedChildren&&<a className="button secondary" href={children}>Choose a linked child</a>}
        </p>
      </section>}
      {view&&<p className={styles.actions}><a href={root}>Recognition options</a>
        {linked&&<a href={children}>Choose another linked child</a>}</p>}
      {view?.kind==='list'&&list===null&&selection&&<section className="panel" aria-labelledby="recognition-list-unavailable">
        <h2 id="recognition-list-unavailable">Released recognition temporarily unavailable</h2>
        <p role="alert">This page of recognition could not be checked. No records are shown.</p>
        <a className="button secondary" href={memberRecognitionUrl(school.id,selection)}>Retry this recognition page</a>
      </section>}
      {view?.kind==='list'&&list&&<section className="panel" aria-labelledby="released-recognition">
        <h2 id="released-recognition">{linked?'Linked child recognition':'My released recognition'}</h2>
        {entries.length?<ul className="academic-list">{entries.map(({title,kind,recordedOn,releasedOn,href},index)=><li key={href}>
          <div><a href={href} aria-describedby={'recognition-dates-'+index}>{title}</a>
            <p id={'recognition-dates-'+index}>{recognitionKindLabel[kind]} · Recorded <time dateTime={recordedOn}>{recordedOn}</time>
              {' · Released '}<time dateTime={releasedOn}>{releasedOn}</time></p></div>
        </li>)}</ul>:<p>No recognition is released for this view.</p>}
        {(first||next)&&<nav aria-label="Recognition pages" className="pagination">
          {first&&<a href={first}>First page</a>}{next&&<a href={next}>Next page</a>}
        </nav>}
      </section>}
      {view?.kind==='detail'&&selection&&!detail&&<section className="panel" aria-labelledby="recognition-unavailable">
        <h2 id="recognition-unavailable">Recognition details unavailable</h2>
        <p role="status">The selected recognition could not be checked right now.</p>
        <p className={styles.actions}>
          <a className="button secondary" href={memberRecognitionUrl(school.id,selection)}>Check this recognition again</a>
          {back&&<a href={back}>Back to released recognition</a>}
        </p>
      </section>}
      {detail&&<section className="panel" aria-labelledby="recognition-detail"><h2 id="recognition-detail">Recognition details</h2>
        <h3>{detail.title}</h3>
        <dl><dt>Achievement type</dt><dd>{recognitionKindLabel[detail.kind]}</dd>
          <dt>Recorded on</dt><dd><time dateTime={detail.recordedOn}>{detail.recordedOn}</time></dd>
          <dt>Released on</dt><dd><time dateTime={detail.releasedOn}>{detail.releasedOn}</time></dd></dl>
        <p>Dates are school-local calendar dates.</p>
        {back&&<a href={back}>Back to released recognition</a>}
      </section>}
    </div>
  </HomeworkFrame>;
}
