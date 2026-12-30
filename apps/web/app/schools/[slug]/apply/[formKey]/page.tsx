import Link from 'next/link';
import { notFound } from 'next/navigation';
import type { Metadata } from 'next';
import { ApiError, schoolBrand } from '../../../../../lib/api';
import { hasOtherPublishedForms, IncompletePublishedApplicationForm, privateReceipt, publishedForm, publishedSchoolForApplicationRetry } from '../../../../../lib/applicant-api';
import { getApplicantCancellation } from '../../../../../lib/applicant-cancellation-api';
import { applicantCancellationPath } from '../../../../../lib/applicant-cancellation-contracts';
import { RevalidatePrivatePage } from '../../../../workspace/[schoolId]/my-report-cards/print-controls';
import { applicantReceiptCheckPath, formRoute, SCHOOL_ADMISSION_LIST_ID, verifiedApplicantStatusPath } from '../../../../../lib/applicant-contracts';
import { publicHomepageLanguage } from '../../../../../lib/public-school-language';
import { sessionToken } from '../../../../../lib/auth';
import { EduverseMark } from '../../../../mark';
import { ApplicantForm } from './form';

export const metadata: Metadata = {title: 'School application', robots: {index:false,follow:false}};
const submittedAt = new Intl.DateTimeFormat('en-IN', {dateStyle:'medium',timeStyle:'medium',timeZone:'UTC'});
const status = {OPEN:'Under review',ADMITTED:'Approved',REJECTED:'Not approved',WITHDRAWN:'Withdrawn'} as const;

function isTemporaryReadFailure(error:unknown) {
  return (error instanceof ApiError&&error.status>=500&&error.status<600)||
    (error instanceof DOMException&&error.name==='TimeoutError');
}

function temporaryReceipt(error:unknown) {
  if (isTemporaryReadFailure(error) || (error instanceof ApiError && error.status===429) ||
      (error instanceof TypeError && error.message==='fetch failed' && error.cause instanceof Error) ||
      (error instanceof DOMException && error.name==='AbortError')) return {kind:'unavailable' as const};
  throw error;
}

async function receiptCheck(slug:string,formKey:string,token:string|null) {
  const scope={slug,formKey}, here=applicantReceiptCheckPath(scope);
  const observed=token ? await privateReceipt(token,slug,formKey).catch(temporaryReceipt) : {kind:'sign-in' as const};
  const signIn='/auth/login?'+new URLSearchParams({applySchool:slug,applyForm:formKey,applyView:'receipt-check'});
  return <div className="page-shell">
    <RevalidatePrivatePage/>
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <h1>Check application receipt</h1>
      <section className="panel" aria-label="Private application receipt">
        {observed.kind==='found'?<>
          <p role="status">A submission receipt was found for this form.</p>
          <dl>
            <dt>Application reference</dt><dd><code>{observed.receipt.reference}</code></dd>
            <dt>Submitted at</dt><dd><time dateTime={observed.receipt.submittedAt}>{submittedAt.format(new Date(observed.receipt.submittedAt))} UTC</time></dd>
          </dl>
          <p>This confirms a recorded submission, not the current application outcome or which attempt was accepted.</p>
          <p><a className="text-link" href={verifiedApplicantStatusPath(scope)}>Check verified status only</a></p>
        </>:observed.kind==='sign-in'?<>
          <p role="status">Sign in with the same verified account you used to apply.</p>
          <form action={signIn} method="post"><button className="button" type="submit">Sign in to check this receipt</button></form>
        </>:<>
          <p role="status">{observed.kind==='missing'
            ? 'No receipt was available when we checked. This does not confirm that submission failed.'
            : 'We couldn’t verify the receipt. This does not confirm that submission failed.'}</p>
          <p><a className="button secondary" href={here}>Check this receipt again</a></p>
        </>}
      </section>
    </main>
  </div>;
}

export default async function PublicApplicationPage({params,searchParams}: {
  params:Promise<{slug:string;formKey:string}>;
  searchParams?:Promise<Record<string,string|string[]|undefined>>;
}) {
  const route = formRoute.safeParse(await params);
  if (!route.success) notFound();
  const {slug,formKey}=route.data;
  const query=(await searchParams)??{};
  const view=query.view;
  if (view!==undefined && (view!=='receipt' || Object.keys(query).length!==1)) notFound();
  const token=await sessionToken();
  if (view==='receipt') return receiptCheck(slug,formKey,token);
  const [published,receiptRead]=await Promise.all([
    publishedForm(slug,formKey).then((form)=>({kind:'loaded' as const,form})).catch((error:unknown)=>{
      if (error instanceof IncompletePublishedApplicationForm || isTemporaryReadFailure(error))
        return {kind:'unavailable' as const,error};
      throw error;
    }),
    token?privateReceipt(token,slug,formKey).catch(temporaryReceipt):null,
  ]);
  const receipt=receiptRead?.kind==='found'?receiptRead.receipt:null;
  const signInAgain=receiptRead?.kind==='sign-in';
  const signInAfterPublicOutage=signInAgain&&published.kind==='unavailable'&&(
    (published.error instanceof ApiError&&[502,503,504].includes(published.error.status))||
    (published.error instanceof DOMException&&published.error.name==='TimeoutError'));
  const publicRetry=!token&&published.kind==='unavailable'&&(
    published.error instanceof IncompletePublishedApplicationForm||
    (published.error instanceof ApiError&&[502,503,504].includes(published.error.status))||
    (published.error instanceof DOMException&&published.error.name==='TimeoutError'))
    ?await publishedSchoolForApplicationRetry(slug):false;
  const checkFormAgain=published.kind==='unavailable'&&(
    publicRetry||(published.error instanceof IncompletePublishedApplicationForm&&receiptRead?.kind==='missing'));
  // A signed-in receipt outage can show the same exact read-only retry even
  // if the public form is also unavailable. For anonymous recovery, a fresh exact
  // public school read is required; it says nothing about whether the form is open.
  // A known expired session can still offer same-form sign-in without
  // treating an unrelated temporary public failure as a closed form.
  if (published.kind==='unavailable'&&!receipt&&receiptRead?.kind!=='unavailable'&&!checkFormAgain&&!signInAfterPublicOutage)
    throw published.error;
  const form=published.kind==='loaded'?published.form:null;
  // Branding is optional display context for the anonymous published form only.
  // It never decides availability or changes the verified application target.
  const brand = !token && form ? await schoolBrand(slug).catch(() => null) : null;
  const publicLanguage = !token && form
    ? publicHomepageLanguage(brand?.slug === slug ? brand.locale : 'en', query.language)
    : null;
  const publicCopy = publicLanguage?.copy;
  const authoredLang = publicLanguage?.canSwitch ? '' : undefined;
  const home = '/schools/' + slug + (publicLanguage?.englishOverride ? '?language=en' : '');
  // Anonymous discovery is separate from any signed-in receipt or sign-in recovery.
  const otherForms = !token && published.kind === 'loaded' && !form
    ? await hasOtherPublishedForms(slug,formKey) : false;
  const cancellation=token&&receipt?.outcome==='OPEN'
    ?await getApplicantCancellation(token,{slug,formKey}).catch(()=>null):null;
  // The separate owner-verified reads may straddle a stage change. Keep
  // the immutable receipt facts, but do not choose either mutable outcome.
  const outcomeUnverified=receipt?.outcome==='OPEN'&&!!cancellation&&cancellation.outcome!==receipt.outcome;
  const statusUrl=applicantCancellationPath({slug,formKey});
  const privateStatusUrl=verifiedApplicantStatusPath({slug,formKey});
  const signIn='/auth/login?'+new URLSearchParams({applySchool:slug,applyForm:formKey});
  return <div className="page-shell" lang={publicCopy?.lang}>
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      {token&&<form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form>}
    </header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href={home}>{publicCopy?.applicationHome ?? 'School home'}</Link></nav>
      {publicLanguage?.canSwitch && <nav className="workspace-tools" aria-label={publicLanguage.copy.languageOptions}>
        <a className="text-link" href={'/schools/' + slug + '/apply/' + formKey} lang="hi" aria-current={publicLanguage.copy.lang === 'hi' ? 'true' : undefined}>हिन्दी</a>
        <a className="text-link" href={'/schools/' + slug + '/apply/' + formKey + '?language=en'} lang="en" aria-current={publicLanguage.copy.lang === 'en' ? 'true' : undefined}>English</a>
      </nav>}
      <p className="eyebrow">{publicCopy?.sections.ADMISSIONS ?? 'Admissions'}</p>
      <h1 lang={authoredLang}>{form?.title ?? (receipt?'Your school application':'School application')}</h1>
      {receipt?<section className="panel" aria-labelledby="submission-status">
        <RevalidatePrivatePage/>
        <h2 id="submission-status">Application status</h2>
        {outcomeUnverified?<>
          <p id="application-outcome-unverified" role="alert">We couldn’t verify the current application outcome. The receipt below is still your submission record.</p>
          <p><a className="button secondary" aria-describedby="application-outcome-unverified" href={privateStatusUrl}>Check application status again</a></p>
        </>:<p className="lead">{status[receipt.outcome]}</p>}
        <dl>
          <dt>Application reference</dt><dd><code>{receipt.reference}</code></dd>
          <dt>Submitted at</dt><dd><time dateTime={receipt.submittedAt}>{submittedAt.format(new Date(receipt.submittedAt))} UTC</time></dd>
        </dl>
        <p>Keep this reference. You can return here with the same account even after the form closes.{' '}
          <a className="text-link" href={privateStatusUrl}>Check verified status only</a>
        </p>
        {published.kind==='loaded'&&!form&&<p>New applications are not currently available through this form. You can still track the application you submitted.</p>}
        {receipt.outcome==='OPEN'&&!outcomeUnverified&&<p>While your application is under review, you do not need to submit another one.{' '}
          <a className="text-link" href={statusUrl}>Refresh application status</a>
        </p>}
        {!outcomeUnverified&&cancellation?.canCancel&&<p><a className="text-link" href={applicantCancellationPath({slug,formKey},true)}>Review application cancellation</a></p>}
        {receipt.outcome==='ADMITTED'&&<p>Approval is not confirmation of enrollment. Contact the school for next steps.</p>}
      </section>:receiptRead?.kind==='unavailable'?<section className="panel" aria-labelledby="receipt-unavailable">
        <h2 id="receipt-unavailable">Application status temporarily unavailable</h2>
        <p role="alert">We couldn’t check your application status. Check again before trying to submit an application.</p>
        <a className="button secondary" href={statusUrl}>Try checking application status again</a>
        <p><a className="text-link" href={privateStatusUrl}>Check verified status only</a></p>
      </section>:checkFormAgain?<section className="panel" aria-labelledby="application-form-unavailable">
        <h2 id="application-form-unavailable">Application form temporarily unavailable</h2>
        <p role="alert">We couldn’t verify the complete published form. No application details were opened or submitted.</p>
        <a className="button secondary" href={'/schools/'+slug+'/apply/'+formKey}>Check the form again</a>
      </section>:<section className="panel">
        {signInAfterPublicOutage?<p className="lead">We couldn’t check whether this form is accepting applications.</p>
          :form?<p className="lead" lang={authoredLang}>{form.guidance}</p>:<p className="lead">This form is not currently accepting applications.{!signInAgain&&' If you already applied, sign in with the same account to check your status.'}</p>}
        {otherForms&&<p><a className="text-link" href={'/schools/'+slug+'#'+SCHOOL_ADMISSION_LIST_ID}>Browse open applications</a></p>}
        <p><a className="text-link" href={privateStatusUrl}>{publicCopy?.applicationVerifiedStatus ?? 'Check verified status only'}</a></p>
        {signInAgain&&<p role="status">We couldn’t check your application status. Sign in again. If you already applied, use the same account.</p>}
        {form&&token&&!signInAgain?<><p>Enter only the information requested. Do not upload or share identity documents on this page.</p>
          <ApplicantForm slug={slug} formKey={formKey} questions={form.questions} /></>:null}
        <form action={signIn} method="post">
          <button className={token?'button secondary':'button'} type="submit">
            {signInAgain?'Sign in again to check application status':form&&!token?(publicCopy?.applicationSignIn ?? 'Sign in to apply'):token?'Sign in again with a verified email':'Sign in to check application status'}
          </button>
        </form>
      </section>}
    </main>
  </div>;
}
