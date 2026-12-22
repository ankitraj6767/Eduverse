import {z} from 'zod';

export const CLASS_STAFF_INSPECTION_GRANTS=['academics.class-staff.manage','academics.manage','academics.read','schools.roles.manage'] as const;
export const CLASS_STAFF_PAGE_SIZE=24;
export function canInspectClassStaff(permissions:readonly string[]){
  return CLASS_STAFF_INSPECTION_GRANTS.every(grant=>permissions.includes(grant));
}
const id=z.uuid().transform(value=>value.toLowerCase()).refine(value=>value!=='00000000-0000-0000-0000-000000000000');
export const classStaffScope=z.strictObject({school:id,year:id,cls:id});
export type ClassStaffScope=z.output<typeof classStaffScope>;
// A FormData USVString replaces unmatched surrogates with U+FFFD before validation.
// Do not silently query a substituted account identifier.
export const classStaffAccount=z.string().min(1).max(255).regex(/^[^\p{Cc}\p{Cf}\p{Cs}\uFFFD]+$/u)
  .refine(value=>value.trim()===value&&value.length>0);
const cursor=z.string().min(1).max(4096).regex(/^[A-Za-z0-9_.-]+$/);
export const classStaffQuery=z.strictObject({year:id,class:id,cursor:cursor.optional()});
export const classStaffCursor=z.strictObject({scope:classStaffScope,after:classStaffAccount});
export const classStaffAssignment=z.strictObject({subject:classStaffAccount,canMarkAttendance:z.boolean()});
export const exactClassStaffInspection=z.strictObject({assigned:z.boolean(),canMarkAttendance:z.boolean()})
  .refine(value=>value.assigned||!value.canMarkAttendance);
export type ExactClassStaffInspection=z.output<typeof exactClassStaffInspection>;

export function verifyClassStaffPage(raw:unknown,after?:string){
  const rows=z.array(classStaffAssignment).max(CLASS_STAFF_PAGE_SIZE+1).parse(raw);
  // The server sorts by its PostgreSQL collation, which is not JS ordering.
  // Reject duplicate or echoed cursor identities without guessing that collation.
  if(new Set(rows.map(row=>row.subject)).size!==rows.length||rows.some(row=>row.subject===after))
    throw new Error('Unverified class staff page');
  const shown=rows.slice(0,CLASS_STAFF_PAGE_SIZE);
  return {shown,next:rows.length>CLASS_STAFF_PAGE_SIZE?shown.at(-1)?.subject:undefined};
}

export function classStaffPath(raw:ClassStaffScope,after?:string){
  const scope=classStaffScope.parse(raw);
  const query=new URLSearchParams({year:scope.year,class:scope.cls});
  if(after!==undefined)query.set('cursor',cursor.parse(after));
  return '/workspace/'+scope.school+'/academics/class-staff?'+query;
}
