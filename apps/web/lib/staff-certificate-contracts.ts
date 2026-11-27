import {z} from 'zod';
import {schoolIdSchema} from './contracts.ts';

export const CERT_DRAFT='certificates.draft',CERT_REVIEW='certificates.review',CERT_PUBLISH='certificates.publish',CERT_PAGE=20;
export const CERT_GRANTS=[CERT_DRAFT,CERT_REVIEW,CERT_PUBLISH] as const;
const label=(limit:number)=>z.string().min(1).max(limit).regex(/^[^\p{Cc}]+$/u);
const reference=z.string().regex(/^[A-Z0-9][A-Z0-9./_-]{0,39}$/);
const inputReference=z.string().max(40).trim().regex(/^[A-Za-z0-9][A-Za-z0-9./_-]{0,39}$/).transform(value=>value.toUpperCase());
const revision=z.number().int().nonnegative().max(Number.MAX_SAFE_INTEGER);
export const certRevisionInput=z.string().regex(/^(0|[1-9]\d{0,15})$/).transform(Number).pipe(revision.max(Number.MAX_SAFE_INTEGER-1));
export const certPlacement=z.strictObject({academicYearId:schoolIdSchema,academicYearLabel:label(100),classLabel:label(100),section:label(80)});
export const certCapability=z.strictObject({
  canDraft:z.boolean(),canReview:z.boolean(),canPublish:z.boolean(),schoolToday:z.iso.date(),schoolLabel:label(160),studentLabel:label(160),
  eligibleYears:z.array(certPlacement).max(200),
}).refine(row=>(row.canDraft||row.canReview||row.canPublish)&&(row.canDraft||row.eligibleYears.length===0)&&
  new Set(row.eligibleYears.map(({academicYearId})=>academicYearId)).size===row.eligibleYears.length);
export const certScope=z.strictObject({schoolId:schoolIdSchema,studentId:schoolIdSchema});
export const certListFilter=z.strictObject({after:schoolIdSchema.optional()});
export const certDraftInput=z.strictObject({academicYearId:schoolIdSchema,reference:inputReference});
const snapshot={schoolLabel:label(160),studentLabel:label(160),academicYearLabel:label(100),classLabel:label(100),section:label(80),capturedOn:z.iso.date()};
export const certDraftReview=z.strictObject(snapshot);
export const staffCertificate=z.strictObject({
  id:schoolIdSchema,kind:z.literal('BONAFIDE'),reference,...snapshot,
  issuedOn:z.iso.date().nullable(),state:z.enum(['DRAFT','APPROVED','RELEASED','WITHDRAWN']),revision,
}).refine(row=>(row.state==='DRAFT'||row.state==='APPROVED')?row.issuedOn===null:row.issuedOn!==null);
export const certOperation=z.enum(['approval','release','withdrawal']);
export const certActionCapabilities=z.strictObject({canApprove:z.boolean(),canRelease:z.boolean(),canWithdraw:z.boolean()});
export type CertificateScope=z.output<typeof certScope>;
export type StaffCertificate=z.output<typeof staffCertificate>;
export type CertificateOperation=z.output<typeof certOperation>;
export type CertificateCapability=z.output<typeof certCapability>;
export type CertificateDraftReview=z.output<typeof certDraftReview>;
export type CertificateActions=z.output<typeof certActionCapabilities>;
export const CERT_TRANSITIONS={
  approval:{from:'DRAFT',to:'APPROVED',grant:CERT_REVIEW,label:'Approve private draft'},
  release:{from:'APPROVED',to:'RELEASED',grant:CERT_PUBLISH,label:'Release reviewed metadata'},
  withdrawal:{from:'RELEASED',to:'WITHDRAWN',grant:CERT_PUBLISH,label:'Withdraw reviewed metadata'},
} as const;
export const CERT_STATE_LABELS={DRAFT:'Private draft',APPROVED:'Approved · still private',RELEASED:'Released in Eduverse',WITHDRAWN:'Withdrawn'} as const;
export function certificatePath(scope:CertificateScope,id?:string,after?:string){
  const {schoolId,studentId}=certScope.parse(scope);
  if(id&&after)throw new Error('An exact certificate has no page cursor');
  return '/workspace/'+schoolId+'/students/'+studentId+'/certificates'+(id?'/'+schoolIdSchema.parse(id):'')+
    (after?'?'+new URLSearchParams({after:schoolIdSchema.parse(after)}):'');
}
export function certificateGrants(caps:CertificateCapability,permissions:readonly string[]){
  return {canDraft:caps.canDraft&&permissions.includes(CERT_DRAFT),canReview:caps.canReview&&permissions.includes(CERT_REVIEW),
    canPublish:caps.canPublish&&permissions.includes(CERT_PUBLISH)};
}
export function canChangeCertificate(row:StaffCertificate,operation:CertificateOperation,grants:ReturnType<typeof certificateGrants>,
  eligibility:CertificateActions){
  return row.state===CERT_TRANSITIONS[operation].from&&row.revision<Number.MAX_SAFE_INTEGER&&
    (operation==='approval'?grants.canReview&&eligibility.canApprove:
      grants.canPublish&&(operation==='release'?eligibility.canRelease:eligibility.canWithdraw));
}
export function certificateSnapshot(caps:CertificateCapability,year:string):CertificateDraftReview|null {
  const placement=caps.eligibleYears.find(row=>row.academicYearId===year);
  return placement?{schoolLabel:caps.schoolLabel,studentLabel:caps.studentLabel,academicYearLabel:placement.academicYearLabel,
    classLabel:placement.classLabel,section:placement.section,capturedOn:caps.schoolToday}:null;
}
export function sameCertificateSnapshot(a:CertificateDraftReview,b:CertificateDraftReview){
  return a.schoolLabel===b.schoolLabel&&a.studentLabel===b.studentLabel&&a.academicYearLabel===b.academicYearLabel&&
    a.classLabel===b.classLabel&&a.section===b.section&&a.capturedOn===b.capturedOn;
}
