import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {ApiError} from '../../../../../../../../lib/api';
import {academicView} from '../../../../../../../../lib/academic-view';
import {getObjectiveContext,getObjectiveDraft,getPublishedObjectives,UnverifiedObjectiveDraft} from '../../../../../../../../lib/curriculum-objective-api';
import {canWithdrawObjectivePointerOnly,objectiveScope,objectiveWorkspacePath,type ObjectiveScope} from '../../../../../../../../lib/curriculum-objective-contracts';
import {HomeworkFrame} from '../../../../../homework/frame';
import {schoolObjectiveAccess} from '../../../../access';
import {ObjectiveDraftForm,ObjectiveMetadataWithdrawalForm,ObjectivePointerForm,ScopeReviewText} from '../../../../forms';

export const metadata:Metadata={title:'Exact curriculum objectives',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function ExactCurriculumObjectives({params}:{params:Promise<ObjectiveScope>}){
  const parsed=objectiveScope.safeParse(await params);
  if(!parsed.success)notFound();
  const scope=parsed.data,{school,token,grants}=await schoolObjectiveAccess(scope.schoolId);
  const context=await academicView(getObjectiveContext(token,scope));
  const readOnly=grants.canRead&&!grants.canDraft&&!grants.canPublish;
  const chooser=objectiveWorkspacePath(school.id)+'?'+new URLSearchParams({yearId:scope.yearId});
  const unavailable=Symbol('unavailable published objectives');
  const draftUnavailable=Symbol('unavailable private objectives draft');
  const [draft,published]=await Promise.all([
    grants.canDraft||grants.canPublish?academicView(getObjectiveDraft(token,scope)).catch<typeof draftUnavailable>((error:unknown)=>{
      if(error instanceof UnverifiedObjectiveDraft||(error instanceof ApiError&&[502,503,504].includes(error.status))||
          (error instanceof DOMException&&error.name==='TimeoutError'))return draftUnavailable;
      throw error;
    }):null,
    grants.canRead?academicView(getPublishedObjectives(token,scope)).catch<typeof unavailable>((error:unknown)=>{
      if(readOnly&&((error instanceof ApiError&&[502,503,504].includes(error.status))||
          (error instanceof DOMException&&error.name==='TimeoutError')))return unavailable;
      throw error;
    }):null,
  ]);
  if(draft===draftUnavailable||published===unavailable)return <HomeworkFrame schoolId={school.id} schoolName={school.displayName}
      caption="Academic planning" title="Exact curriculum objectives">
    <p role="alert">{draft===draftUnavailable?'Could not verify the current private draft. No changes can be reviewed right now.':
      'Could not check published objectives right now.'}</p>
    <p><a href={objectiveWorkspacePath(school.id,scope)}>Retry these exact objectives</a></p>
    <p><a href={chooser}>Choose another academic scope</a></p>
  </HomeworkFrame>;
  const reviewPublished=draft?.publishedId===draft?.snapshotId?draft:published?.snapshotId===draft?.publishedId?published:null;
  const canAct=draft&&draft.revision<Number.MAX_SAFE_INTEGER;
  const pointerReview=draft?.publishedId&&canWithdrawObjectivePointerOnly(grants,draft)?
    {snapshotId:draft.publishedId,expectedRevision:draft.revision}:null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Academic planning" title="Exact curriculum objectives">
    <p><a href={chooser}>Choose another academic scope</a></p>
    <section className="panel" aria-labelledby="objective-context">
      <h2 id="objective-context">Verified academic scope</h2>
      <p><ScopeReviewText context={context}/></p>
      <p>Goals in this workspace do not allocate the subject, schedule teaching, or describe any learner’s progress.</p>
    </section>
    {(grants.canRead||reviewPublished)&&<section className="panel" aria-labelledby="objective-publication">
      <h2 id="objective-publication">Published objectives</h2>
      {(published??reviewPublished)?<ol>{(published??reviewPublished)?.objectives.map((text,index)=><li key={index}>{text}</li>)}</ol>:
        <p>No objectives are published for this exact scope.</p>}
      {canAct&&grants.canPublish&&draft.canWithdraw&&reviewPublished&&
        <ObjectivePointerForm scope={scope} context={context} draft={draft} snapshot={reviewPublished} action="withdraw"/>}
    </section>}
    {pointerReview&&<section className="panel" aria-labelledby="metadata-only-withdrawal">
      <h2 id="metadata-only-withdrawal">Withdraw a publication without viewing its text</h2>
      <ObjectiveMetadataWithdrawalForm scope={scope} context={context} review={pointerReview}/>
    </section>}
    {(grants.canDraft||grants.canPublish)&&<section className="panel" aria-labelledby="objective-draft">
      <h2 id="objective-draft">Saved private draft</h2>
      {draft?<>
        <p>Snapshot {draft.snapshotId} · Workspace revision {draft.revision}</p>
        <ol>{draft.objectives.map((text,index)=><li key={index}>{text}</li>)}</ol>
        {canAct&&grants.canPublish&&draft.canPublish?
          <ObjectivePointerForm scope={scope} context={context} draft={draft} snapshot={draft} action="publish"/>:
          grants.canPublish&&draft.publishedId!==draft.snapshotId&&<p>Publication is not available for this snapshot and account.
            A different authorized staff member must publish the draft.</p>}
      </>:<p>No draft has been saved in this scope.</p>}
    </section>}
    {grants.canDraft&&(draft?.revision??0)<Number.MAX_SAFE_INTEGER&&<section className="panel" aria-labelledby="objective-editor">
      <h2 id="objective-editor">Edit private curriculum objectives</h2>
      <ObjectiveDraftForm scope={scope} context={context} prior={draft}/>
    </section>}
  </HomeworkFrame>;
}
