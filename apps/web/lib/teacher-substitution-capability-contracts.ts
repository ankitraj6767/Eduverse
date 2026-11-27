import {z} from 'zod';
import {calendarDay} from './calendar-event-contracts.ts';

export const SUBSTITUTIONS_READ='timetable_substitutions.read';
export const SUBSTITUTIONS_DRAFT='timetable_substitutions.draft';
export const SUBSTITUTIONS_PUBLISH='timetable_substitutions.publish';
export const SUBSTITUTIONS_COVER='timetable_substitutions.cover';
export const SUBSTITUTION_GRANTS=[SUBSTITUTIONS_READ,SUBSTITUTIONS_DRAFT,SUBSTITUTIONS_PUBLISH,SUBSTITUTIONS_COVER];
export const substitutionId=z.uuid().transform(id=>id.toLowerCase());
export const substitutionTimezone=z.string().trim().min(1).max(64);
export const teacherSubstitutionCapabilities=z.object({
  canRead:z.boolean(),canDraft:z.boolean(),canPublish:z.boolean(),canCover:z.boolean(),schoolToday:calendarDay,timezone:substitutionTimezone,
});
export type TeacherSubstitutionCapabilities=z.output<typeof teacherSubstitutionCapabilities>;
export function teacherSubstitutionGrants(permissions:string[],caps:TeacherSubstitutionCapabilities){
  return {canRead:caps.canRead&&permissions.includes(SUBSTITUTIONS_READ),canDraft:caps.canDraft&&permissions.includes(SUBSTITUTIONS_DRAFT),
    canPublish:caps.canPublish&&permissions.includes(SUBSTITUTIONS_PUBLISH),canCover:caps.canCover&&permissions.includes(SUBSTITUTIONS_COVER)};
}
export type TeacherSubstitutionGrants=ReturnType<typeof teacherSubstitutionGrants>;
