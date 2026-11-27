import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../lib/academic-view';
import {listCanteenCategories} from '../../../../lib/staff-canteen-api';
import {CANTEEN_PAGE,canteenId,canteenPath} from '../../../../lib/staff-canteen-contracts';
import {HomeworkFrame} from '../homework/frame';
import styles from '../homework/homework.module.css';
import {staffCanteenAccess} from './access';
import {CategoryForm} from './forms';

export const metadata:Metadata={title:'Staff canteen schedules',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffCanteen({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<{category?:string|string[];after?:string|string[]}>}){
  const {school,token,caps,grants}=await staffCanteenAccess((await params).schoolId);
  const query=await searchParams;
  const hasCategories=grants.canRead||grants.canConfigureCategories;
  const after=canteenId.optional().safeParse(query.after);
  if(hasCategories&&!after.success)notFound();
  const rows=hasCategories?await academicView(listCanteenCategories(token,school.id,after.data)):[];
  const visible=rows.slice(0,CANTEEN_PAGE),last=visible.at(-1),base=canteenPath(school.id);
  const exact=canteenId.safeParse(query.category);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Meal planning" title="Staff canteen schedules">
    <p className="lead">Plan school-local service times and food names. This is not ordering, pricing, vendor, allergy, dietary or health information.</p>
    <p>School date {caps.schoolToday} · Current school timezone {caps.timezone}</p>
    {grants.canPublish&&!grants.canRead&&<p>Publication needs an exact reviewed schedule. This workspace cannot show a menu to this account because it does not have menu-read access.</p>}
    {grants.canConfigureCategories&&<section className="panel" aria-labelledby="new-meal-category">
      <h2 id="new-meal-category">Create a meal category</h2><CategoryForm school={school.id} prior={null}/>
    </section>}
    {hasCategories&&<section className="panel" aria-labelledby="meal-categories">
      <h2 id="meal-categories">Meal categories</h2>
      {visible.length?<ul className={styles.items}>{visible.map(category=><li key={category.id} className={styles.item}>
        <h3>{category.label}</h3>
        <p>{category.code} · {category.enabled?'Enabled':'Disabled for new drafts and publication'} · Revision {category.revision}</p>
        {(grants.canRead||grants.canDraft)&&<p><a href={canteenPath(school.id,category.id)}>Open {category.label} menus</a></p>}
        {grants.canConfigureCategories&&category.revision<Number.MAX_SAFE_INTEGER&&<details>
          <summary>Review category changes</summary><CategoryForm school={school.id} prior={category}/>
        </details>}
      </li>)}</ul>:<p>No meal categories on this page.</p>}
      {(after.data||(last&&rows.length>CANTEEN_PAGE))&&<nav className="pagination" aria-label="Meal category pages">
        {after.data&&<a href={base}>First page</a>}
        {last&&rows.length>CANTEEN_PAGE&&<a href={canteenPath(school.id,undefined,undefined,last.id)}>Next page</a>}
      </nav>}
    </section>}
    {(grants.canRead||grants.canDraft)&&<section className="panel" aria-labelledby="exact-meal-category">
      <h2 id="exact-meal-category">Open a known meal category</h2>
      {!grants.canRead&&<p>This account can draft in a verified category but cannot read existing menus.</p>}
      <form action={base} method="get" className={styles.form}>
        <label>Known category ID<input name="category" maxLength={36} required autoComplete="off" defaultValue={exact.data}/></label>
        <button className="button secondary" type="submit">Check category ID</button>
      </form>
      {query.category!==undefined&&!exact.success&&<p role="alert">Enter an exact category UUID.</p>}
      {exact.success&&<p><a className="button secondary" href={canteenPath(school.id,exact.data)}>Open exact category</a></p>}
    </section>}
  </HomeworkFrame>;
}
