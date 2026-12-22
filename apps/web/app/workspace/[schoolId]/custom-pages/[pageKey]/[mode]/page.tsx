import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../../lib/auth';
import {scopeSchema,modeSchema} from '../../../../../../lib/custom-page-private-contracts';
import {privatePagesEnabled,currentPageMember,readDraft,readPublication} from '../../../../../../lib/custom-page-private-api';
import {HomeworkFrame} from '../../../homework/frame';
import {CustomPagePrivateForm} from './form';
export const metadata:Metadata={title:'Private custom page review',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function PrivateCustomPage({params,searchParams}:{params:Promise<{schoolId:string;pageKey:string;mode:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  if(!privatePagesEnabled()||Object.keys(await searchParams).length)notFound();
  const route=await params,scope=scopeSchema.safeParse({school:route.schoolId,page:route.pageKey}),mode=modeSchema.safeParse(route.mode);
  if(!scope.success||!mode.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const member=await currentPageMember(token,scope.data,mode.data).catch(()=>null);if(!member)notFound();
  // Exact successful native response independently proves native feature availability.
  const initial=await (mode.data==='draft'?readDraft(token,scope.data):readPublication(token,scope.data)).catch(()=>null);
  const after=await currentPageMember(token,scope.data,mode.data).catch(()=>null);
  if(!initial||!after||after.slug!==member.slug||token!==await sessionToken())notFound();
  return <HomeworkFrame schoolId={after.id} schoolName={after.displayName} caption="Private custom public page" title={mode.data==='draft'?'Edit an exact typed draft':'Independent publication review'}>
    <p>Known page key: {scope.data.page}. This workspace does not enable a public route.</p>
    <CustomPagePrivateForm key={scope.data.school+':'+scope.data.page+':'+mode.data} scope={scope.data} mode={mode.data} verifiedSchoolSlug={after.slug} initial={initial}/>
  </HomeworkFrame>;
}
