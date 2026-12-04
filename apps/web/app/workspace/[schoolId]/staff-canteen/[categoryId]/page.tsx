import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {listCanteenMenus,readCanteenCategoryContext,UnverifiedStaffCanteenMenuPage} from '../../../../../lib/staff-canteen-api';
import {CANTEEN_PAGE,canteenId,canteenMenuStateLabel,canteenServingDayPath,canteenPath,canteenScope} from '../../../../../lib/staff-canteen-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffCanteenAccess} from '../access';
import {CanteenMenuDraftForm} from '../forms';

export const metadata:Metadata={title:'Exact meal category',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function CanteenCategory({params,searchParams}:{
  params:Promise<{schoolId:string;categoryId:string}>;searchParams:Promise<{after?:string|string[]}>}){
  const exact=canteenScope.safeParse(await params);
  if(!exact.success)notFound();
  const scope=exact.data,{school,token,caps,grants}=await staffCanteenAccess(scope.schoolId);
  if(!grants.canRead&&!grants.canDraft)notFound();
  const after=canteenId.optional().safeParse((await searchParams).after);
  if(grants.canRead&&!after.success)notFound();
  const [category,rows]=await Promise.all([
    academicView(readCanteenCategoryContext(token,scope)),
    grants.canRead?academicView(listCanteenMenus(token,scope,after.data).catch((error:unknown)=>{
      if(error instanceof UnverifiedStaffCanteenMenuPage)return null;
      throw error;
    })):[],
  ]);
  const visible=rows?.slice(0,CANTEEN_PAGE)??[],last=visible.at(-1);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Meal planning" title="Exact meal category">
    <p><a href={canteenPath(school.id)}>Back to staff canteen schedules</a></p>
    <section className="panel" aria-labelledby="category-context">
      <h2 id="category-context">{category.label}</h2>
      <p>{category.enabled?'Enabled for new drafts and publication':'Disabled for new drafts and publication'}</p>
      {grants.canRead&&<form action={canteenServingDayPath(scope)} method="get" className={styles.form}>
        {after.data&&<input type="hidden" name="after" value={after.data}/>}
        <label>Recorded menu date <input type="date" name="day" min="1900-01-01" max="9999-12-31"
          defaultValue={caps.schoolToday} required/></label>
        <button type="submit" className="button secondary">Check this serving date</button>
      </form>}
      {grants.canRead&&(rows===null?<section aria-labelledby="canteen-menu-page-unverified">
        <h3 id="canteen-menu-page-unverified">Menu page could not be verified</h3>
        <p role="status">No serving dates or menu statuses are confirmed for this page.</p>
        <a className="button secondary" href={canteenPath(school.id,category.id,undefined,after.data)}>Retry this menu page</a>
      </section>:<>
        {visible.length?<ul className={styles.items}>{visible.map(menu=><li className={styles.item} key={menu.id}>
          <a href={canteenPath(school.id,category.id,menu.id)+(after.data?'?'+new URLSearchParams({menuAfter:after.data}):'')}>
            Menu for {menu.servingOn} · {canteenMenuStateLabel[menu.state]}</a>
          <p>{menu.startsAt} to {menu.endsAt} ({menu.timezone}) · {menu.categoryLabel}</p>
        </li>)}</ul>:<p>No menus on this page.</p>}
        {(after.data||(last&&rows.length>CANTEEN_PAGE))&&<nav className="pagination" aria-label="Category menu pages">
          {after.data&&<a href={canteenPath(school.id,category.id)}>First page</a>}
          {last&&rows.length>CANTEEN_PAGE&&<a href={canteenPath(school.id,category.id,undefined,last.id)}>Next page</a>}
        </nav>}
      </>)}
    </section>
    {grants.canDraft&&category.enabled&&<section className="panel" aria-labelledby="draft-exact-menu">
      <h2 id="draft-exact-menu">Draft a menu in {category.label}</h2>
      <CanteenMenuDraftForm scope={scope} category={category} prior={null} caps={caps} canRead={grants.canRead}/>
    </section>}
  </HomeworkFrame>;
}
