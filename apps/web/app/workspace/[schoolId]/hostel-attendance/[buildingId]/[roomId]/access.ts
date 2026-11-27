import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../../../lib/academic-view';
import {roomRollCallCapability} from '../../../../../../lib/hostel-attendance-api';
import {HOSTEL_ATTENDANCE_GRANTS,rollCallGrants,type RoomRollCallScope} from '../../../../../../lib/hostel-attendance-contracts';

export async function exactRoomRollCallAccess(scope:RoomRollCallScope,required?:'canRead'|'canManage'){
  const access=await signedSchool(scope.school);
  if(!HOSTEL_ATTENDANCE_GRANTS.some(grant=>access.school.permissions.includes(grant)))notFound();
  const caps=await academicView(roomRollCallCapability(access.token,scope));
  const grants=rollCallGrants(access.school.permissions,caps);
  if(required?!grants[required]:!grants.canRead&&!grants.canManage)notFound();
  return {...access,caps,grants};
}
