import type {Metadata} from 'next';
import {academicView} from '../../../../lib/academic-view';
import {academicYears} from '../../../../lib/api';
import {subjectGroupPath} from '../../../../lib/subject-group-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {subjectGroupsAccess} from './access';

export const metadata:Metadata={title:'Subject groups',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function SubjectGroupYears({params}:{params:Promise<{schoolId:string}>}){
  const {school,token}=await subjectGroupsAccess((await params).schoolId);
  const years=await academicView(academicYears(token,school.id));
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Curriculum catalog" title="Subject groups">
    <p className="lead">Subject groups organize a private list of existing catalog subjects. They do not schedule teaching or create assignments.</p>
    <section className="panel" aria-labelledby="subject-group-years">
      <h2 id="subject-group-years">Choose an academic year</h2>
      {years.length?<ul className={styles.items}>{years.map(year=><li className={styles.item} key={year.id}>
        <a href={subjectGroupPath(school.id,year.id)}>Subject groups for {year.label}</a><p>{year.startsOn} to {year.endsOn}</p>
      </li>)}</ul>:<p>No configured academic years are available.</p>}
    </section>
  </HomeworkFrame>;
}
