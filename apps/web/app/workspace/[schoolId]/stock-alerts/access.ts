import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {schoolStockAlertCapability} from '../../../../lib/stock-alert-api';
import {STOCK_ALERT_GRANTS,stockAlertGrants} from '../../../../lib/stock-alert-contracts';

export async function schoolStockAlertAccess(schoolId:string,required?:'canManage'|'canRead'){
  const access=await signedSchool(schoolId);
  if(!STOCK_ALERT_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(schoolStockAlertCapability(access.token,access.school.id));
  const grants=stockAlertGrants(access.school.permissions,caps);
  if(required?!grants[required]:!grants.canRead&&!grants.canManage)notFound();
  return {...access,grants};
}
