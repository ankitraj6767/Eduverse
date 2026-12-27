import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {ACADEMICS_MANAGE,ACADEMICS_READ,BRAND_PERMISSION} from '../../../../lib/contracts';
import {CAMPUS_DIRECTORY_MANAGE,CAMPUS_DIRECTORY_READ,campusPath} from '../../../../lib/campus-directory-contracts';
import {canHomepageManage,homepageCmsPath} from '../../../../lib/homepage-cms-contracts';
import {schoolModuleLabel} from '../../../../lib/school-module-contracts';
import {SETUP_ADMISSIONS_CONFIGURE,setupAcademicPrograms,setupAdmissionsConfiguration,setupBrand,setupCampus,setupConfigurationPolicies,setupCurrentMembership,setupHomepage,setupModules,setupYearDetails,setupYears,type ConfigurationReview} from '../../../../lib/school-setup-review-api';
import {canOpenSchoolSetupReview,schoolSetupReviewPath,schoolSetupReviewQuery,SETUP_MODULES_MANAGE} from '../../../../lib/school-setup-review-contracts';
import {FEES_MANAGE} from '../../../../lib/fee-plan-contracts';
import {EXAMS_MANAGE} from '../../../../lib/exam-contracts';
import {HomeworkFrame} from '../homework/frame';
import {currentProfile} from '../../../../lib/institution-profile-api';
import {PROFILE_CONFIGURE,profilePath} from '../../../../lib/institution-profile-contracts';
import {sessionToken} from '../../../../lib/auth';
import {ACADEMIC_PROGRAMS_DRAFT} from '../../../../lib/academic-programs-draft-contracts';

export const metadata:Metadata={title:'Review school setup',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

function Unconfirmed({kind}:{kind:'forbidden'|'unavailable'|undefined}){
  if(kind==='forbidden')return <p>Unavailable to this account or disabled for this school. No status was inferred.</p>;
  if(kind==='unavailable')return <p>Could not verify the saved settings. No status was inferred.</p>;
  return <p>This account cannot verify these settings.</p>;
}
function PolicyStatus({review,kind,href}:{review:ConfigurationReview|undefined;kind:'fee plans'|'grading scales';href:string}){
  if(review?.kind==='disabled')return <p>The configured module is disabled. No {kind} were requested.</p>;
  if(review?.kind==='available')return <><p>{review.data.count===0?'No '+kind+' were returned on the checked page.':
    (review.data.more?'At least ':'')+review.data.count+' '+(review.data.count===1?(kind==='fee plans'?'fee plan':'grading scale'):kind)+' recorded on the checked page.'}</p>
    <p><a href={href}>Open {kind}</a></p></>;
  return <Unconfirmed kind={review?.kind}/>;
}
function admissionsCount(count:number,singular:string,label:string){
  return count===0?'No '+label+' were returned on the checked page.':
    (count===100?'At least ':'')+count+' '+(count===1?singular:label)+' recorded on the checked page.';
}
function yearCount(count:number,singular:string,label:string,limit:number){
  return count===0?'No '+label+' returned for this year.':
    (count>=limit?'At least ':'')+count+' '+(count===1?singular:label)+' recorded for this year.';
}

export default async function SchoolSetupReview({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=schoolSetupReviewQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await signedSchool((await params).schoolId);

  const original=school.permissions;
  if(!canOpenSchoolSetupReview(original))notFound();
  const first=(grant:string)=>original.includes(grant);
  if(query.data.year&&!first(ACADEMICS_READ))notFound();

  const base='/workspace/'+school.id;
  let [years,brand,homepage,modules,campus]=await academicView(Promise.all([
    first(ACADEMICS_READ)?setupYears(token,school.id):undefined,
    first(BRAND_PERMISSION)?setupBrand(token,school.id,school.slug):undefined,
    canHomepageManage(original)?setupHomepage(token,school.id):undefined,
    first(SETUP_MODULES_MANAGE)?setupModules(token,school.id):undefined,
    first(CAMPUS_DIRECTORY_READ)?setupCampus(token,school.id):undefined,
  ]));
  let [fees,grading]=await academicView(setupConfigurationPolicies(token,school,modules));
  let selected=years?.kind==='available'?years.data.find(row=>row.id===query.data.year):undefined;
  if(query.data.year&&years?.kind==='available'&&!selected)notFound();
  let academic=selected?await academicView(setupYearDetails(token,school.id,selected)):undefined;

  let admissions=first(SETUP_ADMISSIONS_CONFIGURE)?await academicView(setupAdmissionsConfiguration(token,school)):undefined;

  // Only the original literal grant may request the exact private profile.
  // The native GET itself proves the independent module and grant. Keep
  // only a boolean for discoverability; no profile values reach this page.
  let profileAvailable=false;
  if(first(PROFILE_CONFIGURE)){
    const proof=await currentProfile(token,school.id).catch(()=>null);
    profileAvailable=!!proof&&proof.member.id===school.id&&proof.member.slug===school.slug&&proof.member.displayName===school.displayName;
  }

  // No new entry grant: this count is only for an original literal draft holder
  // who is already entitled to open school setup. Native GET checks its module.
  const programs=first(ACADEMIC_PROGRAMS_DRAFT)&&token===await sessionToken()
    ? await academicView(setupAcademicPrograms(token,school)):undefined;

  // The render can await independent sections and the selected year's reads.
  // Reprove once after ALL reads, preserving only original still-current grants.
  const final=await academicView(setupCurrentMembership(token,school));
  if(final.kind!=='available')notFound();
  const grants=original.filter(grant=>final.data.permissions.includes(grant));
  if(!canOpenSchoolSetupReview(grants))notFound();
  // One final session observation covers every retained private section.
  // A replaced session receives no earlier school labels, evidence or links.
  if(token!==await sessionToken())return <main><h1>Review school setup</h1>
    <p role="status">The current session changed. Reopen school setup for a fresh review.</p>
  </main>;
  const has=(grant:string)=>grants.includes(grant);
  const canAcademic=has(ACADEMICS_READ);
  if(query.data.year&&!canAcademic)notFound();
  const brandAllowed=has(BRAND_PERMISSION),homepageAllowed=canHomepageManage(grants);
  const modulesAllowed=has(SETUP_MODULES_MANAGE),campusRead=has(CAMPUS_DIRECTORY_READ),campusManage=has(CAMPUS_DIRECTORY_MANAGE);
  if(!canAcademic){years=undefined;selected=undefined;academic=undefined;}
  if(!brandAllowed)brand=undefined;
  if(!homepageAllowed)homepage=undefined;
  if(!modulesAllowed)modules=undefined;
  if(!campusRead)campus=undefined;
  if(fees?.kind==='disabled'?!modulesAllowed:!has(FEES_MANAGE))fees=undefined;
  if(grading?.kind==='disabled'?!modulesAllowed:!has(EXAMS_MANAGE))grading=undefined;
  if(profileAvailable)profileAvailable=has(PROFILE_CONFIGURE);
  if(admissions&&!has(SETUP_ADMISSIONS_CONFIGURE))admissions=undefined;
  const showPrograms=programs!==undefined&&has(ACADEMIC_PROGRAMS_DRAFT);

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school onboarding" title="Review school setup">
    <p className="lead">Review saved setup for this school, then continue to the authorized editor. This page makes no changes, publishes nothing and is not a launch-readiness checklist.</p>
    <nav className="pagination" aria-label="School setup review sections">
      <a href="#setup-academic">Academic year</a><a href="#setup-website">Website and branding</a>
      <a href="#setup-campus">Campuses</a><a href="#setup-modules">Modules</a><a href="#setup-policies">Fee and grading policies</a>
      {first(SETUP_ADMISSIONS_CONFIGURE)&&has(SETUP_ADMISSIONS_CONFIGURE)&&<a href="#setup-admissions">Admissions configuration</a>}
    </nav>
    <section className="panel" aria-labelledby="setup-academic">
      <h2 id="setup-academic">Academic year</h2>
      {years?.kind==='available'?<>
        {selected?<><h3>{selected.label}</h3>
          <p><time dateTime={selected.startsOn}>{selected.startsOn}</time> to <time dateTime={selected.endsOn}>{selected.endsOn}</time></p>
          <dl>
            {[{heading:'Terms',singular:'term',noun:'terms',limit:100},{heading:'Classes and sections',singular:'class/section record',noun:'class/section records',limit:400},
              {heading:'Subjects',singular:'subject',noun:'subjects',limit:400}].map(({heading,singular,noun,limit},i)=>{
              const value=academic?.[i];
              return <div key={heading}><dt>{heading}</dt><dd>{value?.kind==='available'?yearCount(value.data,singular,noun,limit):
                value?.kind==='forbidden'?'Unavailable for this account and year.':'Could not verify these records.'}</dd></div>;
            })}
          </dl>
          <p><a href={schoolSetupReviewPath(school.id)}>Review another academic year</a></p>
        </>:years.data.length?<><p>Choose the recorded year you want to review. This does not change the school’s current year.</p>
          <ul>{years.data.map(year=><li key={year.id}><a href={schoolSetupReviewPath(school.id,year.id)}>{year.label} · {year.startsOn} to {year.endsOn}</a></li>)}</ul>
          {years.data.length===200&&<p>This review returned at most 200 years. The absence of a year is not proof that it has no record.</p>}
        </>:<p>No academic-year records were returned.</p>}
      </>:<Unconfirmed kind={years?.kind}/>}
      {(has(ACADEMICS_MANAGE)||canAcademic)&&<p><a href={base+'/academics'+(selected?'?year='+selected.id:'')}>Open academic setup</a>
        {selected&&<> · <a href={base+'/curriculum?year='+selected.id}>Open terms and subjects</a></>}</p>}
    </section>
    <section className="panel" aria-labelledby="setup-website">
      <h2 id="setup-website">Website and branding</h2>
      {brand?.kind==='available'?<>
        <p>Brand settings revision {brand.data.brandRevision}. Public school page setting: <strong>{brand.data.publicEnabled?'Enabled':'Disabled'}</strong>.</p>
        <p>Saved timezone: {brand.data.timezone}. Saved locale: {brand.data.locale}. Saved brand colour: {brand.data.brandColor}.</p>
        {brand.data.publicEnabled&&<p><a href={'/schools/'+school.slug}>Open this school’s configured Eduverse page</a></p>}
      </>:<Unconfirmed kind={brand?.kind}/>}
      {brandAllowed&&<p><a href={base+'/branding'}>Open branding settings</a></p>}
      <h3>Custom school homepage</h3>
      {homepage?.kind==='available'?<>
        <p>{homepage.data.hasDraft?(homepage.data.draftBlocks?homepage.data.draftBlocks+(homepage.data.draftBlocks===1?' section':' sections')+' in the saved draft.':'Saved draft has no sections.'):'No saved homepage draft.'}</p>
        <p>{homepage.data.publishedBlocks?homepage.data.publishedBlocks+(homepage.data.publishedBlocks===1?' section':' sections')+' in the published snapshot.':'No published custom snapshot.'}
          {homepage.data.draftMatches?' The saved draft matches that snapshot.':''}</p>
        <p>A snapshot does not prove that the public page or a custom domain is reachable.</p>
        <p><a href={homepageCmsPath(school.id)}>Open homepage content and preview</a></p>
      </>:<Unconfirmed kind={homepage?.kind}/>}
    </section>
    <section className="panel" aria-labelledby="setup-campus">
      <h2 id="setup-campus">Campuses</h2>
      {campus?.kind==='available'?<p>{campus.data.someActive?'At least one active campus was verified.':campus.data.more?
        'No active campus was found on the checked page. More campus records remain unchecked.':campus.data.recordCount?
        'No active campus is recorded in the returned directory.':'No campus records were returned.'}</p>:<Unconfirmed kind={campus?.kind}/>}
      {(campus?.kind==='available'||campusManage&&campus?.kind!=='forbidden')&&<p><a href={campusPath(school.id)}>Open campus directory</a></p>}
    </section>
    <section className="panel" aria-labelledby="setup-modules">
      <h2 id="setup-modules">Optional modules</h2>
      {modules?.kind==='available'?<>
        {modules.data.length?<ul>{modules.data.map(row=><li key={row.key}>{schoolModuleLabel(row.key)}: <strong>{row.enabled?'Enabled':'Disabled'}</strong> · {row.revision===0?'Catalog default':'School setting'}</li>)}</ul>:
          <p>No module settings were returned.</p>}
        <p>These settings do not grant people access to a module.</p>
        <p><a href={base+'/modules'}>Open module settings</a></p>
      </>:<Unconfirmed kind={modules?.kind}/>}
    </section>
    <section className="panel" aria-labelledby="setup-policies">
      <h2 id="setup-policies">Fee and grading policies</h2>
      <h3>Configured fee plans</h3><PolicyStatus review={fees} kind="fee plans" href={base+'/fees'}/>
      <p>Recorded plans do not establish recurring billing, invoice creation, charges or collection.</p>
      <h3>Latest grading scale versions</h3><PolicyStatus review={grading} kind="grading scales" href={base+'/grading-scales'}/>
      <p>Recorded scale versions do not establish GPA, assessment results or curriculum compliance.</p>
    </section>
    {first(SETUP_ADMISSIONS_CONFIGURE)&&has(SETUP_ADMISSIONS_CONFIGURE)&&<section className="panel" aria-labelledby="setup-admissions">
      <h2 id="setup-admissions">Admissions configuration</h2>
      {admissions?.kind==='available'?<>
        <p>{admissionsCount(admissions.data.pipelines,'admissions pipeline','admissions pipelines')}</p>
        <p>{admissionsCount(admissions.data.forms,'configured admissions form','configured admissions forms')}</p>
        <p>Intake enabled on {admissions.data.enabledForms} of the {admissions.data.forms} returned forms.</p>
        {(admissions.data.forms===100||admissions.data.pipelines===100)&&<p>Only the returned records were checked. More records may exist.</p>}
        <p><a href={base+'/admissions/forms'}>Open admissions form configuration</a></p>
      </>:<Unconfirmed kind={admissions?.kind}/>}
      <p>Saved intake settings do not verify public listing, application eligibility, or applicant records.</p>
    </section>}
    {showPrograms&&<section className="panel" aria-labelledby="setup-programs">
      <h2 id="setup-programs">Academic Programs draft</h2>
      {programs?.kind==='available'?<>
        <p>{programs.data.revision===0?'No saved Academic Programs draft.':
          'Academic Programs draft revision '+programs.data.revision+' · '+programs.data.blockCount+
          (programs.data.blockCount===1?' saved section.':' saved sections.')}</p>
        <p><a href={base+'/academic-programs-draft'}>Open private Academic Programs draft</a></p>
      </>:<Unconfirmed kind={programs?.kind}/>}
      <p>Saved draft metadata does not verify public listing, accreditation, curriculum or delivery.</p>
    </section>}
    {profileAvailable&&<section className="panel" aria-labelledby="setup-institution-profile">
      <h2 id="setup-institution-profile">Institution profile</h2>
      <p><a href={profilePath(school.id)}>Open private institution profile</a></p>
    </section>}
    <p className="hint">This review does not verify institution profile details, admissions workflow definitions, communications or delivery, data imports, or domain activation.</p>
  </HomeworkFrame>;
}
