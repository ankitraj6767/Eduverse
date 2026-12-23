import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicClasses,academicYears} from '../../../../lib/api';
import {academicView} from '../../../../lib/academic-view';
import {ACADEMICS_MANAGE} from '../../../../lib/contracts';
import {subjects,terms} from '../../../../lib/curriculum-api';
import {objectiveId,objectiveTuple,objectiveWorkspacePath} from '../../../../lib/curriculum-objective-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {schoolObjectiveAccess} from './access';

export const metadata:Metadata={title:'Curriculum objectives',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function CurriculumObjectiveLanding({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>}){
  const {school,token,grants}=await schoolObjectiveAccess((await params).schoolId);
  const raw=await searchParams,selectedYear=objectiveId.optional().safeParse(raw.yearId);
  if(!selectedYear.success)notFound();
  const years=await academicView(academicYears(token,school.id));
  const year=years.find(item=>item.id===selectedYear.data);
  if(selectedYear.data&&!year)notFound();
  const [classRows,yearTerms,yearSubjects]=year?await academicView(Promise.all([
    academicClasses(token,school.id,year.id),terms(token,school.id,year.id),subjects(token,school.id,year.id),
  ])):[[],[],[]];
  const classes=classRows.filter(item=>item.yearId===year?.id);
  const chosen=objectiveTuple.safeParse(raw);
  const exact=chosen.success&&year&&chosen.data.yearId===year.id&&classes.some(item=>item.id===chosen.data.classId)&&
    yearTerms.some(item=>item.id===chosen.data.termId)&&yearSubjects.some(item=>item.id===chosen.data.subjectId);
  const hasDetails=['classId','termId','subjectId'].some(key=>raw[key]!==undefined);
  const base=objectiveWorkspacePath(school.id);
  const setupScope=year&&school.permissions.includes(ACADEMICS_MANAGE)
    ? '/workspace/'+school.id+'/' : null;
  const setupYear=year?'?'+new URLSearchParams({year:year.id}):'';
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Academic planning" title="Curriculum objectives">
    <p className="lead">Choose an exact academic year, configured term, class and catalog subject. These are private learning goals,
      not teaching allocations, a timetable, or learner progress records.</p>
    {grants.canRead&&<p><a className="button secondary" href={base+'/selected-publication-summary'}>Check selected curriculum publication counts</a></p>}
    <section className="panel" aria-labelledby="objective-year">
      <h2 id="objective-year">Choose an academic year</h2>
      {years.length?<form action={base} method="get" className={styles.form}>
        <label>Academic year<select name="yearId" required defaultValue={year?.id??''}>
          <option value="">Choose a configured year</option>
          {years.map(item=><option key={item.id} value={item.id}>{item.label} · {item.startsOn} to {item.endsOn}</option>)}
        </select></label>
        <button className="button secondary" type="submit">Load configured choices</button>
      </form>:<p>No academic year is available to this account.</p>}
    </section>
    {year&&<section className="panel" aria-labelledby="objective-tuple">
      <h2 id="objective-tuple">Choose scope in {year.label}</h2>
      {classes.length>0&&yearTerms.length>0&&yearSubjects.length>0?<form action={base} method="get" className={styles.form}>
        <input name="yearId" type="hidden" value={year.id}/>
        <label>Configured term<select name="termId" required defaultValue={exact?chosen.data.termId:''}>
          <option value="">Choose a term</option>
          {yearTerms.map(item=><option key={item.id} value={item.id}>{item.label} · {item.startsOn} to {item.endsOn}</option>)}
        </select></label>
        <label>Configured class<select name="classId" required defaultValue={exact?chosen.data.classId:''}>
          <option value="">Choose a class</option>
          {classes.map(item=><option key={item.id} value={item.id}>{item.label}{item.section?' · '+item.section:''}</option>)}
        </select></label>
        <label>Catalog subject<select name="subjectId" required defaultValue={exact?chosen.data.subjectId:''}>
          <option value="">Choose a subject</option>
          {yearSubjects.map(item=><option key={item.id} value={item.id}>{item.code} · {item.label}</option>)}
        </select></label>
        <button type="submit" className="button secondary">Check this exact scope</button>
      </form>:<>
        <p>This year needs an available term, class and subject before an exact objectives workspace can be opened.</p>
        {setupScope&&classes.length===0&&<p><a href={setupScope+'academics'+setupYear}>Open class setup for this year</a></p>}
        {setupScope&&(yearTerms.length===0||yearSubjects.length===0)&&
          <p><a href={setupScope+'curriculum'+setupYear}>Open term and subject setup for this year</a></p>}
      </>}
      {hasDetails&&!exact&&<p role="alert">Select one configured term, class and catalog subject for this same year.</p>}
      {exact&&<p><a className="button primary" href={objectiveWorkspacePath(school.id,chosen.data)}>Open this exact objectives workspace</a></p>}
    </section>}
  </HomeworkFrame>;
}
