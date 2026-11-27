import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../lib/academic-view';
import {listStaffLeaveAdminCategories} from '../../../../../lib/staff-leave-admin-api';
import {LEAVE_ADMIN_PAGE,leaveAdminPageQuery,staffLeaveAdminPath} from '../../../../../lib/staff-leave-admin-contracts';
import {HomeworkFrame} from '../../homework/frame';
import styles from '../../homework/homework.module.css';
import {staffLeaveAdminAccess} from '../access';
import {LeaveCategoryForm} from '../forms';

export const metadata:Metadata={title:'Staff leave categories',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function StaffLeaveCategories({params,searchParams}:{
  params:Promise<{schoolId:string}>;searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const query=leaveAdminPageQuery.safeParse(await searchParams);
  if(!query.success)notFound();
  const {school,token}=await staffLeaveAdminAccess((await params).schoolId,'canConfigure');
  const {after}=query.data,all=await academicView(listStaffLeaveAdminCategories(token,school.id,after));
  const rows=all.slice(0,LEAVE_ADMIN_PAGE),next=all.length>LEAVE_ADMIN_PAGE&&rows.at(-1)?.id;
  return <HomeworkFrame title="Staff leave categories" caption="Private category configuration" schoolId={school.id} schoolName={school.displayName}>
    <p><a href={staffLeaveAdminPath(school.id)}>Back to staff leave administration</a></p>
    <div className={styles.layout+' '+styles.columns}>
      <section className={'panel '+styles.panel} aria-labelledby="staff-leave-category-list">
        <h2 id="staff-leave-category-list">Enabled and disabled categories</h2>
        {rows.length?<ul className={styles.items}>{rows.map(row=><li className={styles.item} key={row.id+':'+row.revision}>
          <h3>{row.label}</h3><p>{row.code} · {row.enabled?'Enabled':'Disabled'}</p>
          {row.revision<Number.MAX_SAFE_INTEGER&&<details><summary>Review category settings</summary>
            <LeaveCategoryForm school={school.id} row={row} after={after}/>
          </details>}
        </li>)}</ul>:<p>No categories on this page.</p>}
        {(after||next)&&<nav className="pagination" aria-label="Leave category pages">
          {after&&<a href={staffLeaveAdminPath(school.id,'categories')}>First page</a>}
          {next&&<a href={staffLeaveAdminPath(school.id,'categories',undefined,next)}>Next page</a>}
        </nav>}
      </section>
      <section className={'panel '+styles.panel} aria-label="New leave category">
        <h2>Create a category</h2>
        <LeaveCategoryForm school={school.id} after={after}/>
      </section>
    </div>
  </HomeworkFrame>;
}
