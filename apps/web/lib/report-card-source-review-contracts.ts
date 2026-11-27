import {z} from 'zod';

export const academicReportSourceGrants=['reports.cards.publish','academics.manage'] as const;
export function canReviewReleasedReportSources(permissions:readonly string[]){
  return academicReportSourceGrants.every((grant)=>permissions.includes(grant));
}
const id=z.uuid();
export const releasedReportScope=z.strictObject({schoolId:id,yearId:id,termId:id,studentId:id});
export const releasedReportVersion=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
export const reportSourceProof=releasedReportScope.extend({version:releasedReportVersion});
export const reportSourceQuery=z.strictObject({review:z.string().min(30).max(1700)});
export const examSourceMarker=z.enum([
  'NOT_INCLUDED','NO_CAPTURED_REFERENCES','UNAVAILABLE','WITHDRAWN_REFERENCE',
  'NEWER_RELEASED_REFERENCE','CAPTURED_REFERENCES_DELIVERABLE',
]);
export const attendanceSourceMarker=z.enum(['NOT_INCLUDED','NOT_VERSIONED']);
export const releasedReportSources=z.strictObject({
  version:releasedReportVersion,examSources:examSourceMarker,attendanceSources:attendanceSourceMarker,
});
export type ReleasedReportScope=z.output<typeof releasedReportScope>;
export type ReportSourceProof=z.output<typeof reportSourceProof>;
export type ReleasedReportSources=z.output<typeof releasedReportSources>;
export const examSourceMessages:Record<z.output<typeof examSourceMarker>,{label:string;detail:string}>={
  NOT_INCLUDED:{label:'Not included',detail:'This released report version does not include an exam section.'},
  NO_CAPTURED_REFERENCES:{label:'No captured references',detail:'There are no exam-mark references in this released section. This does not mean the term has no exams.'},
  UNAVAILABLE:{label:'Source review unavailable',detail:'The captured exam sources could not be verified here.'},
  WITHDRAWN_REFERENCE:{label:'A captured reference was withdrawn',detail:'At least one exact exam-mark release referenced by this version was explicitly withdrawn.'},
  NEWER_RELEASED_REFERENCE:{label:'A newer released source exists',detail:'At least one captured exam-mark reference has a newer currently released mark. The captured references remain deliverable.'},
  CAPTURED_REFERENCES_DELIVERABLE:{label:'Captured references remain deliverable',detail:'Only the exam-mark releases captured by this version were checked.'},
};
export const attendanceSourceMessages:Record<z.output<typeof attendanceSourceMarker>,{label:string;detail:string}>={
  NOT_INCLUDED:{label:'Not included',detail:'This released report version does not include an attendance section.'},
  NOT_VERSIONED:{label:'Not versioned',detail:'This attendance section is not versioned. Attendance records, availability and changes were not checked.'},
};
export function releasedReportReviewPath(scope:ReleasedReportScope,review?:string){
  const {schoolId,yearId,termId,studentId}=releasedReportScope.parse(scope);
  const original='/workspace/'+schoolId+'/report-cards/'+yearId+'/'+termId+'/'+studentId+'/review';
  return review?original+'/released-sources?'+new URLSearchParams({review}):original;
}
export function reportSourcesMatchRelease(result:ReleasedReportSources,expectedVersion:number){
  return result.version===releasedReportVersion.parse(expectedVersion);
}
