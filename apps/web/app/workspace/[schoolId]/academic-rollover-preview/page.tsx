import {randomUUID} from 'node:crypto';
import type {Metadata} from 'next';
import {academicClasses,academicYears,ApiError} from '../../../../lib/api';
import {academicView} from '../../../../lib/academic-view';
import {ACADEMICS_READ} from '../../../../lib/contracts';
import {getRolloverPreview} from '../../../../lib/academic-rollover-api';
import {academicRolloverPath,rolloverChoice,rolloverYears,ROLLOVER_REASON_KEYS,ROLLOVER_REASON_LABELS,type RolloverOffering}
  from '../../../../lib/academic-rollover-contracts';
import {individualRolloverPath,learnerReviewScope} from '../../../../lib/academic-rollover-learner-review-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {academicRolloverAccess} from './access';
import {checkRolloverReview,runRolloverDiagnostic} from './actions';
import {RolloverCohortReview} from './review';
import {ExactRolloverDiagnostic} from './diagnostic';

export const metadata:Metadata={title:'Academic rollover preview',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
const choiceKeys=['sourceYearId','sourceClassId','targetYearId','targetClassId'] as const;
function upstreamUnavailable(cause:unknown):boolean{
  return cause instanceof ApiError&&cause.status>=500&&cause.status<600;
}
function optionalCatalog<T>(request:Promise<T>):Promise<T|null>{
  return academicView(request.catch((cause:unknown)=>{
    if(upstreamUnavailable(cause))return null;
    throw cause;
  }));
}
function Offering({heading,value}:{heading:string;value:RolloverOffering}){
  return <div>
    <h3>{heading}</h3>
    <p>{value.yearLabel} · {value.classLabel}{value.section?' · Section '+value.section:''}</p>
    <p><time dateTime={value.startsOn}>{value.startsOn}</time> to <time dateTime={value.endsOn}>{value.endsOn}</time></p>
  </div>;
}
export default async function AcademicRolloverPreviewPage({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const {school,token}=await academicRolloverAccess((await params).schoolId);
  const query=await searchParams,base=academicRolloverPath(school.id);
  const choice=rolloverChoice.safeParse(query),yearsChoice=rolloverYears.safeParse(query);
  const hasClassInputs=query.sourceClassId!==undefined||query.targetClassId!==undefined;
  const hasSelection=choiceKeys.some(key=>query[key]!==undefined);
  const hasDirectory=school.permissions.includes(ACADEMICS_READ);
  const years=hasDirectory?await optionalCatalog(academicYears(token,school.id)):[];
  const selectedSource=yearsChoice.success?years?.find(year=>year.id===yearsChoice.data.sourceYearId):undefined;
  const selectedTarget=yearsChoice.success?years?.find(year=>year.id===yearsChoice.data.targetYearId):undefined;
  const classLists=selectedSource&&selectedTarget?await Promise.all([
    optionalCatalog(academicClasses(token,school.id,selectedSource.id)),
    ...(selectedSource.id!==selectedTarget.id?[optionalCatalog(academicClasses(token,school.id,selectedTarget.id))]:[]),
  ]):[];
  const classCatalogUnavailable=classLists.some(list=>list===null);
  const sourceClasses=classLists[0]?.filter(row=>row.yearId===selectedSource?.id)??[];
  const targetClasses=(classLists[1]??classLists[0])?.filter(row=>row.yearId===selectedTarget?.id)??[];
  const scope=choice.success?{school:school.id,...choice.data}:null;
  const result=scope?await academicView(getRolloverPreview(token,scope).then(preview=>({kind:'ready' as const,preview})).catch((cause:unknown)=>{
    if(cause instanceof ApiError&&cause.status===422)return {kind:'over-limit' as const};
    if(upstreamUnavailable(cause))return {kind:'unavailable' as const};
    throw cause;
  })):null;
  const preview=result?.kind==='ready'?result.preview:null;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Academic planning" title="Academic rollover preview">
    <p className="lead">Compare one exact source class with one exact target class. This preview is read-only. It does not promote learners, modify enrollment, or create jobs.</p>
    {hasDirectory&&<section className="panel" aria-labelledby="rollover-year-class">
      <h2 id="rollover-year-class">Select source and target classes</h2>
      {years?.length?<form action={base} method="get" className={styles.form} aria-label="Choose exact academic years">
        <label>Source academic year<select name="sourceYearId" required defaultValue={selectedSource?.id??''}>
          <option value="">Choose the source year</option>
          {years.map(year=><option key={year.id} value={year.id}>{year.label} · {year.startsOn} to {year.endsOn}</option>)}
        </select></label>
        <label>Target academic year<select name="targetYearId" required defaultValue={selectedTarget?.id??''}>
          <option value="">Choose the target year</option>
          {years.map(year=><option key={year.id} value={year.id}>{year.label} · {year.startsOn} to {year.endsOn}</option>)}
        </select></label>
        <button type="submit" className="button secondary">Load classes for these years</button>
      </form>:years&&<p>No academic years were available to this account.</p>}
      {(years===null||classCatalogUnavailable)&&<p role="status">Academic year or class options could not be loaded. Reload to retry the picker, or use exact IDs you already know.</p>}
      {selectedSource&&selectedTarget&&!classCatalogUnavailable&&(sourceClasses.length&&targetClasses.length?
        <form action={base} method="get" className={styles.form} aria-label="Preview two exact classes">
          <input name="sourceYearId" type="hidden" value={selectedSource.id}/>
          <input name="targetYearId" type="hidden" value={selectedTarget.id}/>
          <label>Source class in {selectedSource.label}<select name="sourceClassId" required
            defaultValue={sourceClasses.find(row=>row.id===choice.data?.sourceClassId)?.id??''}>
            <option value="">Choose the source class</option>
            {sourceClasses.map(row=><option key={row.id} value={row.id}>{row.label}{row.section?' · '+row.section:''}</option>)}
          </select></label>
          <label>Target class in {selectedTarget.label}<select name="targetClassId" required
            defaultValue={targetClasses.find(row=>row.id===choice.data?.targetClassId)?.id??''}>
            <option value="">Choose the target class</option>
            {targetClasses.map(row=><option key={row.id} value={row.id}>{row.label}{row.section?' · '+row.section:''}</option>)}
          </select></label>
          <button type="submit" className="button primary">Preview exact classes</button>
        </form>:<p>Both selected years must have an available class.</p>)}
    </section>}
    <section className="panel" aria-labelledby="known-offering-ids">
      <h2 id="known-offering-ids">Preview by known year and class IDs</h2>
      <form action={base} method="get" className={styles.form} aria-label="Preview known exact class IDs">
        <label>Known source year ID<input name="sourceYearId" maxLength={36} required autoComplete="off" defaultValue={yearsChoice.data?.sourceYearId}/></label>
        <label>Known source class ID<input name="sourceClassId" maxLength={36} required autoComplete="off" defaultValue={choice.data?.sourceClassId}/></label>
        <label>Known target year ID<input name="targetYearId" maxLength={36} required autoComplete="off" defaultValue={yearsChoice.data?.targetYearId}/></label>
        <label>Known target class ID<input name="targetClassId" maxLength={36} required autoComplete="off" defaultValue={choice.data?.targetClassId}/></label>
        <button type="submit" className="button secondary">Preview known classes</button>
      </form>
      {hasSelection&&!choice.success&&(hasClassInputs||!yearsChoice.success)&&<p role="alert">Choose two exact year and class combinations, or enter their valid UUIDs.</p>}
    </section>
    {result?.kind==='over-limit'&&<section className="panel" aria-labelledby="rollover-too-large">
      <h2 id="rollover-too-large">Preview unavailable</h2>
      <p role="alert">This source class exceeds 1,000 learners. No partial counts or learner diagnostics are shown.</p>
    </section>}
    {result?.kind==='unavailable'&&<section className="panel" aria-labelledby="rollover-temporary-error">
      <h2 id="rollover-temporary-error">Preview temporarily unavailable</h2>
      <p role="alert">Submit the same exact class IDs again to retry. No counts or learner diagnostics are shown.</p>
    </section>}
    {scope&&learnerReviewScope.safeParse(scope).success&&<section className="panel" aria-labelledby="individual-rollover-entry">
      <h2 id="individual-rollover-entry">Individual read-only review</h2>
      <p>Inspect a known learner in these exact classes without relying on aggregate counts. Reviewed rollover actions are not available.</p>
      <a className="button secondary" href={individualRolloverPath(scope)}>Open individual rollover review</a>
      <p>Check an explicit selection of known learners against the existing manual promotion reasons, without applying or approving a rollover.</p>
      <a className="button secondary" href={base+'/selected-cohort?'+new URLSearchParams(rolloverChoice.parse(scope))}>Check selected learner exceptions</a>
    </section>}
    {preview&&scope&&<>
      <section className="panel" aria-labelledby="rollover-counts">
        <h2 id="rollover-counts">Exact class preview</h2>
        <div className={styles.layout+' '+styles.columns}><Offering heading="Source class" value={preview.source}/><Offering heading="Target class" value={preview.target}/></div>
        <p>School date: <time dateTime={preview.schoolToday}>{preview.schoolToday}</time>.</p>
        <p>{preview.targetIsNextYear?'The target starts at the earliest configured date after the source year ends.':
          'The target is not a configured next year. Exact existing promotions are still shown in their own categories.'}</p>
        <dl className="summary-grid">
          <div><dt>Source cohort size</dt><dd>{preview.counts.total}</dd></div>
          {ROLLOVER_REASON_KEYS.map(key=><div key={key}><dt>{ROLLOVER_REASON_LABELS[key]}</dt><dd>{preview.counts[key]}</dd></div>)}
        </dl>
        <p className="hint">These counts describe the current snapshot only. Nothing is reserved or approved.</p>
      </section>
      <RolloverCohortReview key={randomUUID()}
        check={checkRolloverReview.bind(null,scope,preview.snapshot,preview.schoolToday)}
        refreshPath={academicRolloverPath(school.id,scope)}/>
      {preview.counts.total>0&&<section className="panel" aria-labelledby="exact-rollover-reason">
        <h2 id="exact-rollover-reason">Check one known learner</h2>
        <ExactRolloverDiagnostic diagnose={runRolloverDiagnostic.bind(null,scope,preview.snapshot,preview.schoolToday)}
          refreshPath={academicRolloverPath(school.id,scope)}/>
      </section>}
    </>}
  </HomeworkFrame>;
}
