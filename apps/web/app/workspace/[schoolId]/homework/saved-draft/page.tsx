import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../lib/academic-view';
import {ApiError} from '../../../../../lib/api';
import {key,sessionToken} from '../../../../../lib/auth';
import {exactClassHomework,currentHomeworkManager} from '../../../../../lib/homework-api';
import {HOMEWORK_MANAGE,homeworkUrl} from '../../../../../lib/homework-contracts';
import {immutableHomeworkBasis,openSavedHomework,savedHomeworkPath,savedHomeworkQuery} from '../../../../../lib/homework-saved-draft';
import {reviewUrl,SUBMISSIONS_READ} from '../../../../../lib/homework-review-contracts';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {HomeworkFrame} from '../frame';
import {PublicationForm} from '../forms';
import styles from '../homework.module.css';

export const metadata:Metadata={title:'Review saved homework draft',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function recover(cause:unknown){
  if(cause instanceof ApiError&&[401,403,404].includes(cause.status))return academicView<never>(Promise.reject(cause));
  return null;
}
export default async function SavedHomeworkDraftPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=savedHomeworkQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);
  if(!school.permissions.includes(HOMEWORK_MANAGE))notFound();
  const selection=await openSavedHomework(key(),token,school.id,query.data.selection);
  if(!selection)notFound();
  const {scope}=selection;
  const manager=await currentHomeworkManager(token,scope,sessionToken).catch(async cause=>{
    await recover(cause);return undefined;
  });
  if(manager===null)notFound();
  const exact=manager?await exactClassHomework(token,scope,selection.id).catch(recover):null;
  let draft=exact&&immutableHomeworkBasis(exact)===selection.basis?exact:null;
  if(draft){
    const final=await currentHomeworkManager(token,scope,sessionToken).catch(async cause=>{
      await recover(cause);return undefined;
    });
    if(final===null)notFound();
    if(!final||!manager||manager.slug!==school.slug||final.slug!==manager.slug)draft=null;
  }
  const back=homeworkUrl(scope), here=savedHomeworkPath(school.id,query.data.selection);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private class homework" title="Review saved homework draft">
    <RevalidatePrivatePage/>
    <p><a className="button secondary" href={back}>Back to this class’s homework</a></p>
    {draft?<section className="panel" aria-labelledby="saved-homework">
      <h2 id="saved-homework">{draft.title}</h2>
      <p>{draft.subjectLabel} · Due <time dateTime={draft.dueOn}>{draft.dueOn}</time></p>
      <p className={styles.instructions}>{draft.instructions}</p>
      {draft.revision===0&&!draft.published?<PublicationForm scope={scope} item={draft} continuationOnly/>:
        <><p role="status">{draft.published?'This exact assignment is currently published.':'This assignment changed after it was saved. Review it in class homework before taking another action.'}</p>
          {draft.published&&school.permissions.includes(SUBMISSIONS_READ)&&<a className="button secondary"
            href={reviewUrl({...scope,homeworkId:draft.id})}>Review submissions for this assignment</a>}</>}
    </section>:<section className="panel">
      <p role="alert">The exact saved draft could not be verified. No assignment details are shown. This check made no changes.</p>
      <a className="button secondary" href={here}>Check this exact draft again</a>
    </section>}
  </HomeworkFrame>;
}
