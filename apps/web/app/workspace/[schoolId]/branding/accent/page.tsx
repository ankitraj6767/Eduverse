import type {Metadata} from 'next';
import Link from 'next/link';
import {notFound,redirect} from 'next/navigation';
import {sessionToken} from '../../../../../lib/auth';
import {accentSchoolId,accentSessionProof,readReviewedAccent} from '../../../../../lib/reviewed-school-accent';
import {RevalidatePrivatePage} from '../../my-report-cards/print-controls';
import {changeReviewedAccent} from './actions';
import {ReviewedAccentForm} from './form';

export const metadata:Metadata={title:'Reviewed school accent',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';
export default async function ReviewedSchoolAccent({params}:{params:Promise<{schoolId:string}>}){
 const id=accentSchoolId.safeParse((await params).schoolId);if(!id.success)notFound();
 const token=await sessionToken();if(!token)redirect('/workspace');
 const context=await readReviewedAccent(token,id.data).catch(()=>null);
 if(!context||await sessionToken()!==token)notFound();
 const action=changeReviewedAccent.bind(null,context,accentSessionProof(token));
 return <div className="page-shell"><RevalidatePrivatePage/><main className="workspace-main" id="content">
  <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={'/workspace/'+id.data+'/branding'}>Branding settings</Link></nav>
  <h1>Reviewed school accent</h1>
  <p className="lead">Change only this exact school’s accent color. The existing whole-brand editor remains separate.</p>
  <dl><dt>School</dt><dd>{context.displayName}</dd><dt>School slug</dt><dd>{context.slug}</dd>
   <dt>Timezone</dt><dd>{context.timezone}</dd><dt>Locale</dt><dd>{context.locale}</dd>
   <dt>Publication status</dt><dd>{context.publicEnabled?'Already public':'Private'}</dd>
   <dt>Branding revision</dt><dd>{context.brandRevision}</dd></dl>
  <ReviewedAccentForm key={context.schoolId+':'+context.brandRevision} context={context} action={action}/>
 </main></div>;
}
