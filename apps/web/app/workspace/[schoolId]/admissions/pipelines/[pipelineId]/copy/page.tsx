import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../../../lib/auth';
import {pipelineCopyScope} from '../../../../../../../lib/reviewed-pipeline-copy-contracts';
import {currentPipelineConfigurer,readExactPipelineSource} from '../../../../../../../lib/reviewed-pipeline-copy-api';
import {EduverseMark} from '../../../../../../mark';
import {ReviewedPipelineCopyForm} from './form';

export const metadata:Metadata={title:'Review immutable admission pipeline copy',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedAdmissionPipelineCopyPage({params,searchParams}:{
  params:Promise<{schoolId:string;pipelineId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(Object.keys(await searchParams).length)notFound();
  const route=await params,parsed=pipelineCopyScope.safeParse({school:route.schoolId,source:route.pipelineId});
  if(!parsed.success)notFound();
  const scope=parsed.data,token=await sessionToken();if(!token)redirect('/workspace');
  const school=await currentPipelineConfigurer(token,scope.school).catch(()=>null);
  if(!school||token!==await sessionToken())notFound();
  const source=await readExactPipelineSource(token,scope).catch(()=>null);
  if(!source||!await currentPipelineConfigurer(token,scope.school).catch(()=>null)||token!==await sessionToken())notFound();
  const back='/workspace/'+school.id+'/admissions/pipelines/'+source.id;
  return <div className="page-shell"><header className="masthead">
    <Link className="wordmark" href="/"><EduverseMark/>Eduverse</Link>
    <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
  </header><main id="content" tabIndex={-1} className="workspace-main">
    <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={back}>Original admission pipeline</Link></nav>
    <p className="eyebrow">Private admissions configuration · {school.displayName}</p><h1>Copy immutable pipeline as new</h1>
    <p className="lead">Source: <bdi>{source.label}</bdi>. A new independently named pipeline preserves every existing case, form and original workflow reference. Nothing is reassigned here.</p>
    <ReviewedPipelineCopyForm key={scope.school+':'+scope.source} scope={scope} initial={source}/>
  </main></div>;
}
