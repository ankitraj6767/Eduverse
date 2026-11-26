import 'server-only';
import {notFound} from 'next/navigation';
import {academicView,signedSchool} from '../../../../lib/academic-view';
import {academicClasses,academicYears} from '../../../../lib/api';
import {assignedClasses} from '../../../../lib/assigned-class-api';
import {ACADEMICS_MANAGE,ACADEMICS_READ} from '../../../../lib/contracts';
import {staffAnnouncementCapability} from '../../../../lib/staff-announcement-api';
import {ANNOUNCEMENTS_READ,ANNOUNCEMENTS_MANAGE,type AnnouncementScope} from '../../../../lib/staff-announcement-contracts';

export async function staffAnnouncementAccess(raw:string){
  const access=await signedSchool(raw);
  if(![ANNOUNCEMENTS_READ,ANNOUNCEMENTS_MANAGE].some((permission)=>access.school.permissions.includes(permission)))notFound();
  const caps=await academicView(staffAnnouncementCapability(access.token,access.school.id));
  if(!caps.canRead)notFound();
  const mayManage=caps.canManage&&access.school.permissions.includes(ANNOUNCEMENTS_MANAGE);
  return {...access,mayManage,schoolWideManage:mayManage&&caps.schoolWideManage,
    academicManager:access.school.permissions.includes(ACADEMICS_MANAGE),
    catalogRead:access.school.permissions.includes(ACADEMICS_READ)};
}
type Context=Awaited<ReturnType<typeof staffAnnouncementAccess>>;
export async function announcementAudiencePicker(ctx:Context,yearId?:string){
  if(ctx.catalogRead){
    const years=await academicView(academicYears(ctx.token,ctx.school.id));
    const year=years.find(({id})=>id===yearId);
    if(yearId&&!year)notFound();
    const rows=year?await academicView(academicClasses(ctx.token,ctx.school.id,year.id)):[];
    return {years,classes:rows.map((row)=>({yearId:row.yearId,classId:row.id,label:row.label,section:row.section,yearLabel:year!.label}))};
  }
  const classes=await academicView(assignedClasses(ctx.token,ctx.school.id));
  if(yearId&&!classes.some((row)=>row.yearId===yearId))notFound();
  return {years:[],classes:yearId?classes.filter((row)=>row.yearId===yearId):classes};
}
export async function exactAnnouncementAccess(scope:AnnouncementScope,write=false,provided?:Context){
  const ctx=provided??await staffAnnouncementAccess(scope.school);
  if(ctx.school.id!==scope.school)notFound();
  if(!scope.schoolClass){
    if(write&&!ctx.schoolWideManage)notFound();
    return {...ctx,canManage:ctx.schoolWideManage,audience:'School-wide'};
  }
  const choices=await announcementAudiencePicker(ctx,scope.year);
  const group=choices.classes.find((row)=>row.yearId===scope.year&&row.classId===scope.schoolClass);
  if(!group)notFound();
  const currentAssignment=ctx.mayManage&&!ctx.academicManager&&ctx.catalogRead?
    (await academicView(assignedClasses(ctx.token,ctx.school.id))).some((row)=>row.yearId===scope.year&&row.classId===scope.schoolClass):
    !ctx.catalogRead;
  const canManage=ctx.mayManage&&(ctx.academicManager||currentAssignment);
  if(write&&!canManage)notFound();
  return {...ctx,canManage,audience:group.label+' · Section '+group.section+' · '+group.yearLabel};
}
