import type {Metadata} from 'next';
import {notFound,redirect} from 'next/navigation';
import {ApiError,memberships} from '../../../../lib/api';
import {sessionToken,key} from '../../../../lib/auth';
import {academicView} from '../../../../lib/academic-view';
import {academicConfigurationComparisonPath,canCompareAcademicConfiguration,configurationComparisonChoice,
  configurationComparisonId,configurationStatusLabels,type ConfigurationComparison} from '../../../../lib/academic-configuration-comparison-contracts';
import {readAcademicConfigurationComparison,readConfigurationYearOptions} from '../../../../lib/academic-configuration-comparison-api';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {canCopyClassCatalogue,catalogueCopyScope,matchesCatalogueComparison,type CatalogueCopyEnvelope}
  from '../../../../lib/academic-class-catalogue-copy-contracts';
import {readCatalogueCopyReview} from '../../../../lib/academic-class-catalogue-copy-api';
import {sealCatalogueCopy} from '../../../../lib/academic-class-catalogue-copy-ticket';
import {ConfirmClassCatalogue,KnownClassCatalogueReceipt} from './class-copy-form';
import {subjectCopyNavigation} from '../../../../lib/academic-subject-catalogue-copy-api';
import {termPlanEnabled,termPlanNavigation} from '../../../../lib/academic-term-catalogue-plan-api';

export const metadata:Metadata={title:'Academic year configuration comparison',robots:{index:false,follow:false},referrer:'same-origin'};
export const dynamic='force-dynamic';

async function exactSchool(token:string,id:string){
  const matches=(await academicView(memberships(token,{requireCompleteResponse:true}))).filter(item=>item.id===id);
  if(matches.length!==1||!canCompareAcademicConfiguration(matches[0].permissions))notFound();
  return matches[0];
}
function Window({start,end}:{start:string|null|undefined;end:string|null|undefined}){
  return start&&end?<><time dateTime={start}>{start}</time> to <time dateTime={end}>{end}</time></>:
    <>Not configured</>;
}
function Comparison({value}:{value:ConfigurationComparison}){
  return <>
    <section className="panel" aria-labelledby="exact-year-comparison">
      <h2 id="exact-year-comparison">Exact year comparison</h2>
      <div className={styles.layout+' '+styles.columns}>
        <div><h3>Source year</h3><p>{value.source.label}</p><p><Window start={value.source.startsOn} end={value.source.endsOn}/></p></div>
        <div><h3>Target year</h3><p>{value.target.label}</p><p><Window start={value.target.startsOn} end={value.target.endsOn}/></p></div>
      </div>
      <p className="hint">A current read-only observation of stored configuration. Different values are not necessarily errors.
        Nothing is copied, date-shifted, approved or reserved. This does not establish enrollment or rollover eligibility.</p>
    </section>
    <section className="panel" aria-labelledby="compared-classes">
      <h2 id="compared-classes">Classes and sections</h2>
      {value.classes.length?<div className="table-scroll academic-table" role="region" aria-label="Compared class configuration" tabIndex={0}>
        <table><thead><tr><th scope="col">Class label</th><th scope="col">Section</th><th scope="col">Comparison</th></tr></thead>
          <tbody>{value.classes.map(row=><tr key={JSON.stringify([row.label,row.section])}><td>{row.label}</td><td>{row.section}</td>
            <td>{configurationStatusLabels[row.status]}</td></tr>)}</tbody></table>
      </div>:<p>Neither year has a configured class or section.</p>}
    </section>
    <section className="panel" aria-labelledby="compared-subjects">
      <h2 id="compared-subjects">Subjects by exact code</h2>
      {value.subjects.length?<div className="table-scroll academic-table" role="region" aria-label="Compared subject configuration" tabIndex={0}>
        <table><thead><tr><th scope="col">Subject code</th><th scope="col">Source label</th><th scope="col">Target label</th><th scope="col">Comparison</th></tr></thead>
          <tbody>{value.subjects.map(row=><tr key={row.code}><td>{row.code}</td><td>{row.sourceLabel??'Not configured'}</td>
            <td>{row.targetLabel??'Not configured'}</td><td>{configurationStatusLabels[row.status]}</td></tr>)}</tbody></table>
      </div>:<p>Neither year has a configured subject.</p>}
    </section>
    <section className="panel" aria-labelledby="compared-terms">
      <h2 id="compared-terms">Terms by exact label</h2>
      {value.terms.length?<div className="table-scroll academic-table" role="region" aria-label="Compared term configuration" tabIndex={0}>
        <table><thead><tr><th scope="col">Term label</th><th scope="col">Stored source dates</th><th scope="col">Stored target dates</th><th scope="col">Comparison</th></tr></thead>
          <tbody>{value.terms.map(row=><tr key={row.label}><td>{row.label}</td>
            <td><Window start={row.sourceStartsOn} end={row.sourceEndsOn}/></td>
            <td><Window start={row.targetStartsOn} end={row.targetEndsOn}/></td>
            <td>{configurationStatusLabels[row.status]}</td></tr>)}</tbody></table>
      </div>:<p>Neither year has a configured term.</p>}
    </section>
  </>;
}
export default async function AcademicConfigurationComparisonPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const schoolId=configurationComparisonId.safeParse((await params).schoolId);
  if(!schoolId.success)notFound();
  const token=await sessionToken();
  if(!token)redirect('/workspace');
  const school=await exactSchool(token,schoolId.data);
  const query=await searchParams,choice=configurationComparisonChoice.safeParse(query);
  const base=academicConfigurationComparisonPath(school.id);
  const hasQuery=Object.keys(query).length>0;
  const options=await academicView(readConfigurationYearOptions(token,school.id).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&[401,403,404].includes(cause.status))throw cause;
    return null;
  }));
  const result=choice.success?await academicView(readAcademicConfigurationComparison(token,{school:school.id,...choice.data})
    .then(value=>({kind:'ready' as const,value})).catch((cause:unknown)=>{
      if(cause instanceof ApiError){
        if([401,403,404].includes(cause.status))throw cause;
        if(cause.status===422)return {kind:'over-limit' as const};
        if(cause.status===409)return {kind:'stale' as const};
      }
      return {kind:'unavailable' as const};
    })):null;
  let copyEnvelope:CatalogueCopyEnvelope|null=null,copyRecoveryAvailable=false;
  const copyScope=choice.success?catalogueCopyScope.safeParse({school:school.id,...choice.data}):null;
  if(copyScope?.success&&result?.kind==='ready'&&canCopyClassCatalogue(school.permissions)){
    try{
      const review=await readCatalogueCopyReview(token,copyScope.data);
      if(matchesCatalogueComparison(review,result.value)){
        copyEnvelope={scope:copyScope.data,review};copyRecoveryAvailable=true;
      }
    }catch(cause){
      // A native conflict or bounded rejection occurred only after current
      // feature/scope authorization. No fresh copy may be offered. A known
      // prior opaque operation can still be checked through its GET receipt.
      if(cause instanceof ApiError&&[409,422].includes(cause.status))copyRecoveryAvailable=true;
    }
  }
  let subjectMode:'review'|'receipt'|null=null;
  if(copyScope?.success&&result?.kind==='ready'&&canCopyClassCatalogue(school.permissions)){
    subjectMode=await subjectCopyNavigation(token,copyScope.data,result.value);
  }
  let termMode:'plan'|'receipt'|null=null;
  if(termPlanEnabled()&&copyScope?.success&&result?.kind==='ready'&&canCopyClassCatalogue(school.permissions)){
    termMode=await termPlanNavigation(token,copyScope.data,result.value,sessionToken);
    if(await sessionToken()!==token)notFound();
  }
  // Do not return a fetched comparison or copy proof after losing grants
  // while requests were running. The exact same bearer must remain current.
  const current=await exactSchool(token,schoolId.data);
  let copyTicket:string|null=null;
  if(copyRecoveryAvailable){
    if(!canCopyClassCatalogue(current.permissions)||await sessionToken()!==token){copyEnvelope=null;copyRecoveryAvailable=false;}
    else if(copyEnvelope){
      try{copyTicket=await sealCatalogueCopy(key(),token,copyEnvelope);}catch{copyEnvelope=null;copyRecoveryAvailable=false;}
    }
  }
  if(subjectMode&&(!canCopyClassCatalogue(current.permissions)||await sessionToken()!==token))subjectMode=null;
  if(termMode&&(!canCopyClassCatalogue(current.permissions)||await sessionToken()!==token))termMode=null;
  const source=options?.find(year=>year.id===choice.data?.sourceYearId);
  const target=options?.find(year=>year.id===choice.data?.targetYearId);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Academic planning" title="Academic year configuration comparison">
    <p className="lead">Compare existing classes and sections, subjects and terms in two exact academic years of this school.
      This is read-only configuration evidence, not a rollover policy or copy action.</p>
    <section className="panel" aria-labelledby="comparison-year-picker">
      <h2 id="comparison-year-picker">Choose two distinct academic years</h2>
      {options?.length?<form method="get" action={base} className={styles.form} aria-label="Choose exact configuration years">
        <label>Source academic year<select name="sourceYearId" required defaultValue={source?.id??''}>
          <option value="">Choose source year</option>
          {options.map(year=><option key={year.id} value={year.id}>{year.label} · {year.startsOn} to {year.endsOn}</option>)}
        </select></label>
        <label>Target academic year<select name="targetYearId" required defaultValue={target?.id??''}>
          <option value="">Choose target year</option>
          {options.map(year=><option key={year.id} value={year.id}>{year.label} · {year.startsOn} to {year.endsOn}</option>)}
        </select></label>
        <button type="submit" className="button primary">Compare selected years</button>
      </form>:options&&<p>No academic years were available.</p>}
      {options?.length===200&&<p className="hint">The year directory is bounded to 200 entries. Use exact IDs for other known years.</p>}
      {options===null&&<p role="status">Academic year options could not be verified. Reload the page to retry, or enter known exact IDs.</p>}
      <form method="get" action={base} className={styles.form} aria-label="Compare known exact year IDs">
        <label>Known source year ID<input name="sourceYearId" required maxLength={36} autoComplete="off" defaultValue={choice.data?.sourceYearId}/></label>
        <label>Known target year ID<input name="targetYearId" required maxLength={36} autoComplete="off" defaultValue={choice.data?.targetYearId}/></label>
        <button type="submit" className="button secondary">Compare known years</button>
      </form>
      {hasQuery&&!choice.success&&<p role="alert">Choose two distinct exact year IDs. No comparison was requested.</p>}
    </section>
    {result?.kind==='ready'&&<Comparison value={result.value}/>}
    {subjectMode&&choice.success&&<section className="panel" aria-label="Reviewed subject catalogue">
      <h2>Reviewed subject catalogue</h2>
      <p><a href={base+'/subject-copy?'+new URLSearchParams(choice.data)}>{subjectMode==='review'?
        'Review exact subject catalogue generation':'Check exact historical subject catalogue receipt'}</a></p>
      <p>Separate exact native review and current authority are required on that page. No dates, terms or assignments are copied.</p>
    </section>}
    {termMode&&choice.success&&<section className="panel" aria-label="Reviewed academic term plan">
      <h2>Reviewed academic term plan</h2>
      <p><a href={base+'/term-plan?'+new URLSearchParams(choice.data)}>{termMode==='plan'?
        'Review explicit next-year term dates':'Check exact historical term plan receipt'}</a></p>
      <p>Separate exact native review and current authority are required on that page. No target dates are inferred and nothing is copied here.</p>
    </section>}
    {copyEnvelope&&copyTicket&&<ConfirmClassCatalogue key={copyEnvelope.review.operationId} scope={copyEnvelope.scope}
      review={copyEnvelope.review} ticket={copyTicket}/>}
    {copyRecoveryAvailable&&copyScope?.success&&<KnownClassCatalogueReceipt key={JSON.stringify(copyScope.data)} scope={copyScope.data}/>}
    {result?.kind==='over-limit'&&<section className="panel"><h2>Comparison exceeds the supported limit</h2>
      <p role="alert">At least one selected year exceeds 400 classes, 400 subjects or 100 terms. No partial configuration is displayed.</p></section>}
    {result?.kind==='stale'&&<section className="panel"><h2>Comparison needs a fresh request</h2>
      <p role="alert">The selected configuration could not be verified. Submit the exact years again; no previous comparison is shown.</p></section>}
    {result?.kind==='unavailable'&&<section className="panel"><h2>Comparison temporarily unavailable</h2>
      <p role="alert">No complete current comparison could be verified. Submit the exact years again to retry. No values were copied or changed.</p></section>}
  </HomeworkFrame>;
}
