import {z} from 'zod';

export const academicReportSourceGrants=['reports.cards.publish','academics.manage'] as const;
export function canReviewReleasedReportSources(permissions:readonly string[]){
  return academicReportSourceGrants.every((grant)=>permissions.includes(grant));
}
export function canCompareReleasedAttendance(permissions:readonly string[]){
  return canReviewReleasedReportSources(permissions)&&permissions.includes('attendance.read');
}
const id=z.uuid();
export const releasedReportScope=z.strictObject({schoolId:id,yearId:id,termId:id,studentId:id});
export const releasedReportVersion=z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
export const reportSourceProof=releasedReportScope.extend({version:releasedReportVersion});
export const reportSourceQuery=z.strictObject({review:z.string().min(30).max(1700),compareAttendance:z.literal('true').optional()});
export const examSourceMarker=z.enum([
  'NOT_INCLUDED','NO_CAPTURED_REFERENCES','UNAVAILABLE','WITHDRAWN_REFERENCE',
  'NEWER_RELEASED_REFERENCE','CAPTURED_REFERENCES_DELIVERABLE',
]);
export const attendanceSourceMarker=z.enum(['NOT_INCLUDED','NOT_VERSIONED','CAPTURED_ROWS_MATCH','CAPTURED_ROWS_DIFFER','UNAVAILABLE']);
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
  NOT_VERSIONED:{label:'Not versioned',detail:'This exact released version has no comparable captured attendance evidence. No result about changes can be given.'},
  CAPTURED_ROWS_MATCH:{label:'Captured attendance rows match',detail:'At the time of this check, the recorded attendance rows match the evidence captured for this exact released version. This does not establish attendance completeness or accuracy.'},
  CAPTURED_ROWS_DIFFER:{label:'Captured attendance rows differ',detail:'At the time of this check, the recorded attendance rows differ from the evidence captured for this exact released version. This does not say why they differ or which is correct.'},
  UNAVAILABLE:{label:'Attendance comparison unavailable',detail:'The captured attendance evidence could not be compared here. No match or difference was established.'},
};
export function releasedAttendanceMessage(marker:z.output<typeof attendanceSourceMarker>,compared:boolean){
  if(compared||marker==='NOT_INCLUDED')return attendanceSourceMessages[marker];
  return {label:'Not checked',detail:'Attendance records have not been compared on this view.'};
}
export function releasedReportSourceQueryParams(version:number,compareAttendance=false){
  const result=new URLSearchParams({version:String(releasedReportVersion.parse(version))});
  if(compareAttendance)result.set('compareAttendance','true');
  return result;
}
export function parseReleasedReportSources(raw:unknown,version:number,compareAttendance=false){
  const result=releasedReportSources.parse(raw);
  if(!reportSourcesMatchRelease(result,version))throw Error('Unexpected released report source review version.');
  if(!compareAttendance&&!['NOT_INCLUDED','NOT_VERSIONED'].includes(result.attendanceSources))
    throw Error('Unexpected attendance comparison in passive review.');
  return result;
}
export function releasedReportReviewPath(scope:ReleasedReportScope,review?:string){
  const {schoolId,yearId,termId,studentId}=releasedReportScope.parse(scope);
  const original='/workspace/'+schoolId+'/report-cards/'+yearId+'/'+termId+'/'+studentId+'/review';
  return review?original+'/released-sources?'+new URLSearchParams({review}):original;
}
export function reportSourcesMatchRelease(result:ReleasedReportSources,expectedVersion:number){
  return result.version===releasedReportVersion.parse(expectedVersion);
}
