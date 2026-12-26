import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {key,sessionToken} from '../../../../../lib/auth';
import {categoryObservationPath,sealCategoryObservation} from '../../../../../lib/helpdesk-category-observation';
import {academicView} from '../../../../../lib/academic-view';
import {listStaffHelpdeskCategories} from '../../../../../lib/staff-helpdesk-api';
import {categoryQuery,HELPDESK_PAGE,staffHelpdeskPath} from '../../../../../lib/staff-helpdesk-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffHelpdeskAccess} from '../access';
import {CategoryForm} from '../forms';

export const metadata:Metadata={title:'Helpdesk categories',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function HelpdeskCategories({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=categoryQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await staffHelpdeskAccess((await params).schoolId,'canConfigure');
  const {after}=query.data,all=await academicView(listStaffHelpdeskCategories(token,school.id,after));
  const rows=all.slice(0,HELPDESK_PAGE),next=all.length>HELPDESK_PAGE&&rows.at(-1)?.id;
  const observations=new Map<string,string>();
  if(await sessionToken()===token){
    await Promise.all(rows.map(async row=>{
      try{observations.set(row.id,categoryObservationPath(school.id,await sealCategoryObservation(key(),token,{school:school.id,category:row.id,code:row.code})));}
      catch{/* The ordinary configuration page remains available. */}
    }));
    if(await sessionToken()!==token)observations.clear();
  }
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Helpdesk categories" caption="Staff configuration">
    <p><a href={staffHelpdeskPath(school.id)}>Back to staff helpdesk</a></p>
    <div className={styles.layout+' '+styles.columns}>
      <section className={'panel '+styles.panel} aria-labelledby="category-directory">
        <h2 id="category-directory">Enabled and disabled categories</h2>
        {rows.length?<ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.id+':'+row.revision}>
          <h3>{row.label}</h3><p>{row.code} · {row.enabled?'Enabled':'Disabled'}</p>
          {observations.has(row.id)&&<p><a href={observations.get(row.id)} referrerPolicy="no-referrer">Check current category record</a></p>}
          {row.revision<Number.MAX_SAFE_INTEGER&&<details><summary>Review category settings</summary>
            <CategoryForm school={school.id} row={row} after={after}/>
          </details>}
        </li>)}</ul>:<p>No categories on this page.</p>}
        {(after||next)&&<nav className="pagination" aria-label="Helpdesk category pages">
          {after&&<a href={staffHelpdeskPath(school.id,'categories')}>First page</a>}
          {next&&<a href={staffHelpdeskPath(school.id,'categories',undefined,{after:next})}>Next page</a>}
        </nav>}
      </section>
      <section className={'panel '+styles.panel} aria-labelledby="category-create">
        <h2 id="category-create">Create a category</h2>
        <CategoryForm school={school.id} after={after}/>
      </section>
    </div>
  </HomeworkFrame>;
}
