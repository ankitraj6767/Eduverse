import {z} from 'zod';
import {cursorSchema} from './contracts.ts';

export const GRADUATION_READ='graduation.read';
export const GRADUATION_DRAFT='graduation.draft';
export const GRADUATION_RELEASE='graduation.release';
export const GRADUATION_GRANTS=[GRADUATION_READ,GRADUATION_DRAFT,GRADUATION_RELEASE];
const day=z.iso.date(),id=z.uuid(),label=z.string().min(1).max(160);
const timezone=z.string().min(1).max(64).regex(/^[A-Za-z][A-Za-z0-9_+-]*(?:\/[A-Za-z0-9_+-]+)*$/);
export const graduationReviewedClock=z.strictObject({expectedSchoolDay:day,expectedTimezone:timezone});
export const graduationId=id;
export const graduationScope=z.strictObject({schoolId:id,studentId:id});
export const graduationCaps=z.strictObject({canRead:z.boolean(),canDraft:z.boolean(),canRelease:z.boolean(),schoolToday:day});
export function graduationGrants(permissions:string[],cap:z.output<typeof graduationCaps>){
  const student=permissions.includes('students.read'),academic=student&&permissions.includes('academics.read');
  return {canRead:student&&cap.canRead&&permissions.includes(GRADUATION_READ),
    canDraft:academic&&cap.canDraft&&permissions.includes(GRADUATION_DRAFT),
    canRelease:academic&&cap.canRelease&&permissions.includes(GRADUATION_RELEASE)};
}
export const graduationSource=z.strictObject({academicYearId:id,classId:id});
const placementLabels={academicYearLabel:label,classLabel:label,section:label};
export const graduationContext=graduationSource.extend({...placementLabels,schoolToday:day,timezone});
const revision=z.union([z.literal(1),z.literal(2)]);
const receiptFields={id,state:z.enum(['DRAFT','RELEASED','CANCELLED']),revision};
export const graduationReceipt=z.strictObject(receiptFields).refine(({state,revision})=>revision===(state==='DRAFT'?1:2));
export const graduationRecord=graduationSource.extend({...placementLabels,...receiptFields,draftedOn:day,releasedOn:day.nullable()})
  .refine((record)=>record.revision===(record.state==='DRAFT'?1:2)&&
    (record.state==='RELEASED'?record.releasedOn!==null&&record.releasedOn>=record.draftedOn:record.releasedOn===null));
export const graduationActions=z.strictObject({canRelease:z.boolean(),canCancel:z.boolean(),schoolToday:day.nullable(),timezone:timezone.nullable()})
  .refine(({canRelease,schoolToday,timezone})=>canRelease?(schoolToday!==null&&timezone!==null):(schoolToday===null&&timezone===null));
export const graduationPlacement=z.strictObject({yearId:id,yearLabel:label,startsOn:day,endsOn:day,classId:id,classLabel:label,section:label})
  .refine(({startsOn,endsOn})=>startsOn<=endsOn);
export const graduationPlacements=z.array(graduationPlacement).max(100)
  .refine((rows)=>new Set(rows.map(({yearId})=>yearId)).size===rows.length);
export const graduationSelection=z.discriminatedUnion('kind',[
  z.strictObject({kind:z.literal('placement'),source:graduationSource}),
  z.strictObject({kind:z.literal('record'),id}),
  z.strictObject({kind:z.literal('draft'),source:graduationSource,clock:graduationReviewedClock}),
  z.strictObject({kind:z.literal('release'),id,revision:z.literal(1),clock:graduationReviewedClock}),
  z.strictObject({kind:z.literal('cancel'),id,revision:z.literal(1)}),
]);
export const graduationQuery=z.strictObject({selection:z.string().max(1900).optional(),
  // A directory return hint is never part of the record selector.
  from:z.unknown().optional().transform((value)=>{
    const checked=cursorSchema.safeParse(value);
    return checked.success&&checked.data?checked.data:undefined;
  }),
});
export type GraduationReviewedClock=z.output<typeof graduationReviewedClock>;
export type GraduationScope=z.output<typeof graduationScope>;
export type GraduationSource=z.output<typeof graduationSource>;
export type GraduationSelection=z.output<typeof graduationSelection>;
export type GraduationRecord=z.output<typeof graduationRecord>;

export function graduationPath(scope:GraduationScope,selection?:string,from?:string) {
  const {schoolId,studentId}=graduationScope.parse(scope);
  const root='/workspace/'+schoolId+'/students/'+studentId+'/graduation';
  const query=new URLSearchParams({...(selection?{selection}:{}),...(from?{from:cursorSchema.parse(from)}:{})});
  return query.size?root+'?'+query:root;
}
export function placementIsCurrent(placement:z.output<typeof graduationPlacement>,schoolToday:string){
  const today=day.parse(schoolToday);
  return placement.startsOn<=today&&today<=placement.endsOn;
}

export function sameGraduationClock(review:GraduationReviewedClock,current:{schoolToday:string|null;timezone:string|null}){
  return review.expectedSchoolDay===current.schoolToday&&review.expectedTimezone===current.timezone;
}
