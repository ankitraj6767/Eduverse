import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound,redirect} from 'next/navigation';
import {key,sessionToken} from '../../../../../lib/auth';
import {reviewedModuleQuery,reviewedModuleScope,type ReviewedModuleReview} from '../../../../../lib/reviewed-module-change-contracts';
import {schoolModuleLabel} from '../../../../../lib/school-module-contracts';
import {currentReviewedModuleManager,knownModuleSetting,moduleReviewActor,readReviewedModule} from '../../../../../lib/reviewed-module-change-api';
import {sealReviewedModule} from '../../../../../lib/reviewed-module-change-ticket';
import {moduleEpochFence} from '../../../../../lib/module-epoch-fence';
import {EduverseMark} from '../../../../mark';
import {ReviewedModuleForm,CheckKnownModuleHistoryForm} from './form';

export const metadata:Metadata={title:'Review exact school module toggle',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedModulePage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const q=reviewedModuleQuery.safeParse(await searchParams);if(!q.success)notFound();
  const parsed=reviewedModuleScope.safeParse({school:(await params).schoolId,module:q.data.module});if(!parsed.success)notFound();
  const scope=parsed.data,token=await sessionToken();if(!token)redirect('/workspace');
  const manager=await currentReviewedModuleManager(token,scope.school).catch(()=>null);
  if(!manager||token!==await sessionToken())notFound();
  const actor=moduleReviewActor(token);
  if(!actor)notFound();
  const known=await knownModuleSetting(token,scope).catch(()=>null);
  let review:ReviewedModuleReview|null=null,selection:string|null=null;
  if(known){
    try{
      const exact=await readReviewedModule(token,scope,actor);
      const current=await currentReviewedModuleManager(token,scope.school);
      if(!current||token!==await sessionToken())notFound();
      if(exact.beforeRevision===known.revision&&exact.beforeEnabled===known.enabled){
        const epoch=moduleEpochFence.observe(scope.school,scope.module,exact.beforeRevision);
        if(epoch){
          review=exact;selection=await sealReviewedModule(key(),token,{scope,review:exact,epoch});
        }
      }
    }catch{/* no confirmation when exact native review is unavailable */}
  }
  if(!await currentReviewedModuleManager(token,scope.school).catch(()=>null)||token!==await sessionToken())notFound();
  const back='/workspace/'+scope.school+'/modules';
  return <div className="page-shell"><header className="masthead">
    <Link className="wordmark" href="/"><EduverseMark/>Eduverse</Link>
    <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
  </header><main id="content" className="workspace-main">
    <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={back}>School modules</Link></nav>
    <h1>Review exact {schoolModuleLabel(scope.module)} toggle</h1>
    <p className="lead">Review this already configured school module only. Existing records are retained. Access remains subject to the school’s current permissions.</p>
    {!review||!selection?<section className="panel"><p role="alert">The exact native review is unavailable, stale, or an earlier local change remains unconfirmed. No confirmation is available. Return to module settings to check current state.</p>
      <Link className="button secondary" href={back}>Back to module settings</Link></section>:
      <ReviewedModuleForm key={scope.school+':'+scope.module+':'+review.operationId} school={scope.school} review={review} selection={selection} label={schoolModuleLabel(scope.module)} back={back}/>}
    {known&&<CheckKnownModuleHistoryForm key={scope.school+':'+scope.module} school={scope.school} module={scope.module}/>}
  </main></div>;
}
