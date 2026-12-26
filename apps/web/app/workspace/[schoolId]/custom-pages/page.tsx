import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../lib/auth';
import {privatePagesEnabled} from '../../../../lib/custom-page-private-api';
import {chooserSchoolId,currentCustomPageChooser} from '../../../../lib/custom-page-known-key-chooser';
import {HomeworkFrame} from '../homework/frame';
import {KnownCustomPageForm} from './form';

export const metadata:Metadata={title:'Open a known custom page',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';
export default async function KnownCustomPageChooser({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  if(!privatePagesEnabled()||Object.keys(await searchParams).length)notFound();
  const school=chooserSchoolId.safeParse((await params).schoolId);
  if(!school.success)notFound();
  const token=await sessionToken();if(!token)redirect('/workspace');
  const member=await currentCustomPageChooser(token,school.data);
  if(!member)notFound();
  return <HomeworkFrame schoolId={member.id} schoolName={member.displayName} caption="Private website configuration" title="Open a known custom page">
    <p className="lead">Enter the exact page key you already know. This page does not search or list pages, create a draft, enable a feature or establish that a public page exists. The destination checks current school authority and feature availability independently.</p>
    <section className="panel" aria-labelledby="known-custom-page">
      <h2 id="known-custom-page">Choose an exact page and action</h2>
      <KnownCustomPageForm school={member.id} modes={member.modes}/>
    </section>
  </HomeworkFrame>;
}
