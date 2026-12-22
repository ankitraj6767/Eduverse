import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { sessionToken } from '../../../../../lib/auth';
import { currentRotationOperator } from '../../../../../lib/reviewed-owner-rotation-api';
import { EduverseMark } from '../../../../mark';
import { ReviewedOwnerRotationForm } from './form';

export const metadata: Metadata = {title:'Review exact owner code replacement',robots:{index:false,follow:false}};
export default async function ReviewedOwnerRotationPage(){
  const token=await sessionToken();if(!token)redirect('/workspace');
  let allowed=false;
  try{allowed=await currentRotationOperator(token)&&token===await sessionToken();}catch{/* fail closed */}
  if(!allowed)notFound();
  return <div className="page-shell"><header className="masthead">
    <Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
    <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>
  </header><main id="content" tabIndex={-1} className="workspace-main">
    <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/platform/schools">Private school setup</Link></nav>
    <p className="eyebrow">Platform operations</p><h1>Review exact pending owner code replacement</h1>
    <p className="lead">Replace only a known, unclaimed initial owner invitation. This cannot transfer an established owner, grant you school access, or send an email.</p>
    <ReviewedOwnerRotationForm />
  </main></div>;
}
