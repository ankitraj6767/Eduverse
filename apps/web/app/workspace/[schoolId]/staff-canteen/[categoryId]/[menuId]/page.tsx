import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../lib/academic-view';
import {readCanteenCategoryContext,readCanteenMenu,readCanteenMenuActions} from '../../../../../../lib/staff-canteen-api';
import {canteenArchivedDispositionPath,canteenId,canteenMenuStateLabel,canteenPath,canteenScope,canteenServingDate,copyCanteenMenuPath} from '../../../../../../lib/staff-canteen-contracts';
import {HomeworkFrame} from '../../../homework/frame';
import {staffCanteenAccess} from '../../access';
import {CanteenExactMenuReview,CanteenMenuDraftForm,CanteenTransitionForm} from '../../forms';

export const metadata:Metadata={title:'Exact canteen menu',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';
export default async function CanteenMenuDetail({params,searchParams}:{
  params:Promise<{schoolId:string;categoryId:string;menuId:string}>;
  searchParams:Promise<Record<string,string|string[]|undefined>>;
}){
  const raw=await params,scope=canteenScope.safeParse(raw),menuId=canteenId.safeParse(raw.menuId);
  if(!scope.success||!menuId.success)notFound();
  const {school,token,caps,grants}=await staffCanteenAccess(scope.data.schoolId,'canRead');
  const [category,menu,actions]=await Promise.all([
    academicView(readCanteenCategoryContext(token,scope.data)),
    academicView(readCanteenMenu(token,scope.data,menuId.data)),
    grants.canDraft||grants.canPublish?academicView(readCanteenMenuActions(token,scope.data,menuId.data)):null,
  ]);
  // The originating list cursor is navigation only, never an exact menu input.
  const hint=canteenId.safeParse((await searchParams).menuAfter);
  const menuAfter=hint.success&&hint.data<menu.id?hint.data:undefined;
  const archiveDay=canteenServingDate.safeParse(menu.servingOn);
  const writable=menu.revision<Number.MAX_SAFE_INTEGER;
  const edit=writable&&menu.state==='DRAFT'&&grants.canDraft&&actions?.canEdit;
  const publish=writable&&menu.state==='DRAFT'&&grants.canPublish&&actions?.canPublish;
  const withdraw=writable&&((menu.state==='DRAFT'&&grants.canDraft&&actions?.canAbandon)||(menu.state==='PUBLISHED'&&grants.canPublish&&actions?.canWithdraw));
  const review=<>
    <section className="panel" aria-labelledby="menu-snapshot">
      <h2 id="menu-snapshot">{menu.categoryLabel} menu for {menu.servingOn}</h2>
      <p>{canteenMenuStateLabel[menu.state]} · Revision {menu.revision}</p>
      <p>Original school serving time: {menu.startsAt} to {menu.endsAt} ({menu.timezone})</p>
      <ul>{menu.foods.map(food=><li key={food}>{food}</li>)}</ul>
      {menu.state!=='DRAFT'&&<p>This saved snapshot cannot be edited. Renaming or disabling the category does not alter it.</p>}
      {menu.state==='WITHDRAWN'&&archiveDay.success&&
        <p><a className="button secondary" href={canteenArchivedDispositionPath(scope.data,menu.id,{day:archiveDay.data,menuAfter})}>Check recorded withdrawal disposition</a></p>}
      {menu.state==='PUBLISHED'&&category.enabled&&grants.canDraft&&
        <p><a className="button secondary" href={copyCanteenMenuPath(scope.data,menu.id)}>Use these foods in a new menu draft</a></p>}
      {menu.state==='DRAFT'&&menu.timezone!==caps.timezone&&<p>The school timezone changed to {caps.timezone}. Review and save a draft edit before publishing.</p>}
      {!edit&&!publish&&!withdraw&&<p>No change is available to this signed-in staff account for this exact menu.</p>}
      {publish&&<CanteenTransitionForm scope={scope.data} category={category} menu={menu} target="PUBLISHED"/>}
      {withdraw&&<CanteenTransitionForm scope={scope.data} category={category} menu={menu} target="WITHDRAWN"/>}
    </section>
    {edit&&<section className="panel" aria-labelledby="edit-menu">
      <h2 id="edit-menu">Edit saved menu draft</h2>
      <CanteenMenuDraftForm scope={scope.data} category={category} prior={menu} caps={caps} canRead/>
    </section>}
  </>;
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Meal planning" title="Exact canteen menu">
    <p><a href={canteenPath(school.id,category.id,undefined,menuAfter)}>Back to this meal category</a></p>
    {edit||publish||withdraw?<CanteenExactMenuReview key={[school.id,category.id,menu.id,menu.revision].join(':')}>
      {review}
    </CanteenExactMenuReview>:review}
  </HomeworkFrame>;
}
