import type {Metadata} from 'next';
import {notFound} from 'next/navigation';
import {academicView} from '../../../../../../../lib/academic-view';
import {readCanteenCategoryContext,readCanteenMenu} from '../../../../../../../lib/staff-canteen-api';
import {canteenId,canteenPath,canteenScope} from '../../../../../../../lib/staff-canteen-contracts';
import {HomeworkFrame} from '../../../../homework/frame';
import {staffCanteenAccess} from '../../../access';
import {CanteenMenuDraftForm} from '../../../forms';

export const metadata:Metadata={title:'Use foods in a new menu draft',robots:{index:false,follow:false},referrer:'no-referrer'};
export const dynamic='force-dynamic';

export default async function CopyPublishedCanteenMenu({params}:{
  params:Promise<{schoolId:string;categoryId:string;menuId:string}>;
}){
  const raw=await params,scope=canteenScope.safeParse(raw),menuId=canteenId.safeParse(raw.menuId);
  if(!scope.success||!menuId.success)notFound();
  const {school,token,caps,grants}=await staffCanteenAccess(scope.data.schoolId,'canDraft');
  if(!grants.canRead)notFound();
  const category=await academicView(readCanteenCategoryContext(token,scope.data));
  if(!category.enabled)notFound();
  const menu=await academicView(readCanteenMenu(token,scope.data,menuId.data));
  if(menu.state!=='PUBLISHED')notFound();
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Meal planning" title="Use foods in a new menu draft">
    <p><a href={canteenPath(school.id,category.id,menu.id)}>Back to the source menu</a></p>
    <section className="panel" aria-labelledby="source-menu-draft">
      <h2 id="source-menu-draft">New draft for {category.label}</h2>
      <p>Source: {menu.categoryLabel} · <time dateTime={menu.servingOn}>{menu.servingOn}</time> · Revision {menu.revision}.</p>
      <p>The source date and service hours do not carry over. Saving a new draft does not affect the original, publish the draft, or send a notice.</p>
      <CanteenMenuDraftForm key={[school.id,category.id,menu.id,menu.revision].join(':')} scope={scope.data} category={category}
        prior={null} foodSource={menu} caps={caps} canRead/>
    </section>
  </HomeworkFrame>;
}
