import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';
import {substitutionId,substitutionTimezone,type TeacherSubstitutionGrants} from './teacher-substitution-capability-contracts.ts';

export const SUBSTITUTION_PAGE=20;
export const substitutionPeriod=z.object({year:substitutionId,cls:substitutionId,term:substitutionId,period:substitutionId});
export const substitutionOccurrence=substitutionPeriod.extend({date:calendarDay});
export const substitutionLocation=substitutionOccurrence.extend({school:substitutionId});
const time=z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
const label=z.string().trim().min(1).max(100);
export const substitutionContext=z.object({
  coverOn:calendarDay,startsAt:time,endsAt:time,timezone:substitutionTimezone,classLabel:label,subjectLabel:label,canDraftHere:z.boolean(),
}).refine(row=>row.startsAt<row.endsAt);
export const substitutionCandidate=z.object({id:substitutionId,label});
export const substitutionDraft=z.object({candidateId:substitutionId});
export const substitutionState=z.enum(['DRAFT','ASSIGNED','CANCELLED']);
export const substitutionTarget=z.enum(['ASSIGNED','CANCELLED']);
export const substitutionLabel={DRAFT:'Draft',ASSIGNED:'Assigned',CANCELLED:'Cancelled'} as const;
const revision=z.number().int().min(0).max(2);
const stateRevision=({state,revision}:{state:'DRAFT'|'ASSIGNED'|'CANCELLED';revision:number})=>
  state==='DRAFT'?revision===0:state==='ASSIGNED'?revision===1:revision===1||revision===2;
const fields={id:substitutionId,state:substitutionState,revision};
export const substitutionReceipt=z.object(fields).refine(stateRevision);
export const substitutionRecord=z.object({
  ...fields,candidateId:substitutionId,candidateLabel:label,coverOn:calendarDay,timezone:substitutionTimezone,
}).refine(stateRevision);
export const substitutionActions=z.object({canAssign:z.boolean(),canCancel:z.boolean()});
export const substitutionTransition=z.object({state:substitutionTarget,expectedRevision:revision})
  .refine(row=>row.state==='ASSIGNED'?row.expectedRevision===0:row.expectedRevision<=1);
export const substitutionCursors=z.object({candidateAfter:substitutionId.optional(),coverAfter:substitutionId.optional()});
export const substitutionOptionalCursor=substitutionId.optional();

export type SubstitutionPeriod=z.output<typeof substitutionPeriod>;
export type SubstitutionOccurrence=z.output<typeof substitutionOccurrence>;
export type SubstitutionLocation=z.output<typeof substitutionLocation>;
export type SubstitutionContext=z.output<typeof substitutionContext>;
export type SubstitutionCandidate=z.output<typeof substitutionCandidate>;
export type SubstitutionReceipt=z.output<typeof substitutionReceipt>;
export type SubstitutionRecord=z.output<typeof substitutionRecord>;
export type SubstitutionTransition=z.output<typeof substitutionTransition>;
export type SubstitutionActions=z.output<typeof substitutionActions>;
export type SubstitutionTarget=z.output<typeof substitutionTarget>;

export function canUseSubstitutionTarget(grants:TeacherSubstitutionGrants,record:SubstitutionRecord,action:SubstitutionTarget,flags:SubstitutionActions){
  return action==='ASSIGNED'?record.state==='DRAFT'&&grants.canPublish&&flags.canAssign:
    flags.canCancel&&((record.state==='DRAFT'&&grants.canDraft)||(record.state==='ASSIGNED'&&grants.canPublish));
}
export function sameSubstitutionContext(a:SubstitutionContext,b:SubstitutionContext){
  return a.coverOn===b.coverOn&&a.startsAt===b.startsAt&&a.endsAt===b.endsAt&&a.timezone===b.timezone&&
    a.classLabel===b.classLabel&&a.subjectLabel===b.subjectLabel;
}
export function sameSubstitutionRecord(a:SubstitutionRecord,b:SubstitutionRecord){
  return a.id===b.id&&a.candidateId===b.candidateId&&a.candidateLabel===b.candidateLabel&&a.coverOn===b.coverOn&&
    a.timezone===b.timezone&&a.state===b.state&&a.revision===b.revision;
}
export function staffSubstitutionPath(school:string,scope?:SubstitutionPeriod&{date?:string},record?:string,cursors?:z.output<typeof substitutionCursors>){
  const base='/workspace/'+substitutionId.parse(school)+'/staff-timetable-substitutions';
  if(!scope)return base;
  const period=substitutionPeriod.parse(scope);
  const date=calendarDay.optional().parse(scope.date);
  const filters=substitutionCursors.parse(cursors??{});
  const query=new URLSearchParams(period);
  if(date)query.set('date',date);
  if(filters.candidateAfter)query.set('candidateAfter',filters.candidateAfter);
  if(filters.coverAfter)query.set('coverAfter',filters.coverAfter);
  if(record&&!date)throw Error('Exact cover date is required');
  return base+(date?'/occurrence':'')+(record?'/'+substitutionId.parse(record):'')+'?'+query;
}
export function latestSubstitutionDay(day:string){
  const value=Date.parse(calendarDay.parse(day))+30*86400000;
  return new Date(Math.min(value,Date.parse('9999-12-31'))).toISOString().slice(0,10);
}
