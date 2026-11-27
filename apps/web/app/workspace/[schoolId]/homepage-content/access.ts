import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {getHomepageCmsWorkspace} from '../../../../lib/homepage-cms-api';
import {canHomepageManage,homepageCmsGrants} from '../../../../lib/homepage-cms-contracts';

export async function staffHomepageAccess(schoolId:string){
  const access=await signedSchool(schoolId);
  if(!canHomepageManage(access.school.permissions))notFound();
  const workspace=await academicView(getHomepageCmsWorkspace(access.token,access.school.id));
  return {...access,workspace,grants:homepageCmsGrants(access.school.permissions,workspace)};
}
