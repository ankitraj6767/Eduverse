import {z} from 'zod';
import {schoolIdSchema} from './contracts.ts';

export const OPERATIONS_READ='analytics.overview.read',OPERATIONS_ATTENDANCE_DAYS_BACK=30;
export const operationsDay=z.iso.date().refine(day=>day>='1900-01-01');
export const operationsArea=z.enum(['learners','attendance','admissions','library-inventory','circulation','transport','hostel']);
export type OperationsArea=z.output<typeof operationsArea>;
export const operationsQuery=z.strictObject({day:operationsDay.optional(),area:operationsArea.optional()});
const count=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
const timezone=z.string().min(1).max(80).regex(/^[A-Za-z0-9_+./:-]+$/).refine(value=>{
  try{new Intl.DateTimeFormat('en',{timeZone:value});return true;}catch{return false;}
});
export function minusOperationsDays(day:string,difference:number){
  const current=new Date(operationsDay.parse(day)+'T00:00:00Z');
  current.setUTCDate(current.getUTCDate()-difference);
  return current.toISOString().slice(0,10);
}
const operationDates={schoolToday:operationsDay,earliestAttendanceDay:operationsDay,timezone};
const validDateBounds=({schoolToday,earliestAttendanceDay}:{schoolToday:string;earliestAttendanceDay:string})=>
  operationsDay.safeParse(schoolToday).success&&earliestAttendanceDay===minusOperationsDays(schoolToday,OPERATIONS_ATTENDANCE_DAYS_BACK);
export const operationsCapability=z.strictObject({enabled:z.literal(true),...operationDates}).refine(validDateBounds);
export const operationsOverview=z.strictObject({
  ...operationDates,attendanceDay:operationsDay,
  learners:z.strictObject({rostered:count,placedToday:count}).refine(row=>row.placedToday<=row.rostered).nullable(),
  attendance:z.strictObject({marked:count,present:count,late:count,absent:count,excused:count})
    .refine(row=>BigInt(row.marked)===BigInt(row.present)+BigInt(row.late)+BigInt(row.absent)+BigInt(row.excused)).nullable(),
  admissions:z.strictObject({cases:count}).nullable(),
  libraryInventory:z.strictObject({publishedTitles:count,physicalCopies:count}).nullable(),
  circulation:z.strictObject({openLoans:count,overdueToday:count}).refine(row=>row.overdueToday<=row.openLoans).nullable(),
  transport:z.strictObject({publishedRoutes:count}).nullable(),
  hostel:z.strictObject({activeBeds:count}).nullable(),
}).refine(value=>validDateBounds(value)&&value.attendanceDay>=value.earliestAttendanceDay&&value.attendanceDay<=value.schoolToday);
export type SchoolOperationsOverview=z.output<typeof operationsOverview>;
export type OperationsCard={id:OperationsArea;title:string;detail:string;metrics:{label:string;count:number}[]};
type Metric=[string,number];
const card=(id:OperationsArea,title:string,detail:string,metrics:Metric[]):OperationsCard=>
  ({id,title,detail,metrics:metrics.map(([label,count])=>({label,count}))});
export function schoolOperationsCards(value:SchoolOperationsOverview):OperationsCard[]{
  const {learners,attendance,admissions,libraryInventory,circulation,transport,hostel}=value;
  const cards:OperationsCard[]=[];
  if(learners)cards.push(card('learners','Learners','Learner records and current academic-year placements.',[
    ['On the roster',learners.rostered],['Learners placed in a current academic year',learners.placedToday],
  ]));
  if(attendance)cards.push(card('attendance','Attendance','Recorded attendance marks, not a headcount or attendance rate.',[
    ['Total marked',attendance.marked],['Present',attendance.present],['Late',attendance.late],['Absent',attendance.absent],['Excused',attendance.excused],
  ]));
  if(admissions)cards.push(card('admissions','Admissions','Total admission cases on file.',[['Cases',admissions.cases]]));
  if(libraryInventory)cards.push(card('library-inventory','Library inventory','Physical copies are active copies of published titles.',[
    ['Published titles',libraryInventory.publishedTitles],['Active physical copies',libraryInventory.physicalCopies],
  ]));
  if(circulation)cards.push(card('circulation','Library circulation','Overdue means due before today in the school’s timezone.',[
    ['Open loans',circulation.openLoans],['Overdue today',circulation.overdueToday],
  ]));
  if(transport)cards.push(card('transport','Transport','Published school routes only.',[['Published routes',transport.publishedRoutes]]));
  if(hostel)cards.push(card('hostel','Hostel inventory','Active beds in active rooms and buildings. This is not an occupancy count.',[['Active beds',hostel.activeBeds]]));
  return cards;
}
export function operationsPath(school:string,day?:string,area?:OperationsArea){
  const base='/workspace/'+schoolIdSchema.parse(school)+'/operations';
  const query=new URLSearchParams();
  if(day!==undefined)query.set('day',operationsDay.parse(day));
  if(area!==undefined)query.set('area',operationsArea.parse(area));
  return base+(query.size?'?'+query:'');
}
export function operationsDayLabel(day:string){
  return new Intl.DateTimeFormat('en-GB',{timeZone:'UTC',year:'numeric',month:'short',day:'numeric'}).format(
    new Date(operationsDay.parse(day)+'T00:00:00Z'));
}
