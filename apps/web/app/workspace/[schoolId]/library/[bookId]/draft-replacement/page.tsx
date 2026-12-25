import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../../lib/auth';
import {replacementScope} from '../../../../../../lib/library-draft-replacement-contracts';
import {currentReplacementReview} from '../../../../../../lib/library-draft-replacement-api';
import {HomeworkFrame} from '../../../homework/frame';
import {ReplacementForm} from './form';
export const metadata:Metadata={title:'Review private library draft replacement',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function DraftReplacementPage({params,searchParams}:{
  params:Promise<{schoolId:string;bookId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(Object.keys(await searchParams).length)notFound();
  const route=await params,scope=replacementScope.safeParse({school:route.schoolId,book:route.bookId});
  if(!scope.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const current=await currentReplacementReview(token,scope.data).catch(()=>null);
  if(!current||token!==await sessionToken())notFound();
  return <HomeworkFrame schoolId={scope.data.school} schoolName={current.member.displayName} title="Review private draft replacement" caption="Staff library">
    <p className="lead">Correct the selected never-published draft by archiving its original metadata and creating a new private draft. No copy, loan, reservation, circulation or physical availability is established.</p>
    <ReplacementForm key={scope.data.school+':'+scope.data.book} scope={scope.data} review={current.review}/>
  </HomeworkFrame>;
}
