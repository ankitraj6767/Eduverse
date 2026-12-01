import { z } from 'zod';
import { moduleKeySchema } from './school-module-contracts.ts';

export const AUDIT_EVENTS_READ = 'audit.events.read';
export const AUDIT_EVENT_PAGE = 24;
export const MODULE_SETTING_AUDIT_PREFIX = 'school.module.';
const DAY_MS = 86_400_000;
const MAX_WINDOW = 31 * DAY_MS;
export const auditPrefixes = [
  {value: 'academic.', label: 'Academics and classroom activity'},
  {value: 'admissions.', label: 'Admissions'},
  {value: 'calendar.', label: 'Calendar'},
  {value: 'exams.', label: 'Exams'},
  {value: 'fees.', label: 'Fees'},
  {value: 'reports.cards.', label: 'Report cards'},
  {value: 'school.', label: 'School access and configuration'},
  {value: MODULE_SETTING_AUDIT_PREFIX, label: 'School module setting changes'},
] as const;
const knownPrefixes = z.enum(auditPrefixes.map(({value}) => value));
const safeCursor = z.string().regex(/^[A-Za-z0-9_-]{1,128}$/);
const wallTime = /^(\d{4}-\d{2}-\d{2})T(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?(Z|[+-](?:0\d|1[0-8]):[0-5]\d)$/;
export function validAuditBound(value: string) {
  const parsed = wallTime.exec(value);
  if (!parsed || !z.iso.date().safeParse(parsed[1]).success || parsed[1].startsWith('0000-') || parsed[2] === '-00:00')
    return false;
  return (!/^[+-]18:(?!00$)/.test(parsed[2]) && Number.isFinite(Date.parse(value)));
}
const bound = z.string().max(25).refine(validAuditBound);
export const auditWindowSchema = z.strictObject({
  from: bound, to: bound,
  prefix: z.union([knownPrefixes, z.literal('')]).transform((v) => v || undefined).optional(),
  after: safeCursor.optional(),
}).refine(({from, to}) => {
  const span = Date.parse(to) - Date.parse(from);
  return span > 0 && span <= MAX_WINDOW;
});
export type AuditWindow = z.output<typeof auditWindowSchema>;
const standardActionCode = /^[a-z][a-z0-9-]*(?:\.[a-z][a-z0-9-]*){1,8}$/;
const actionCode = z.string().max(128).refine(action => {
  if (standardActionCode.test(action)) return true;
  // Module settings record the exact configured key, including underscores.
  // Keep the exception limited to the native toggle action shape.
  if (!action.startsWith(MODULE_SETTING_AUDIT_PREFIX)) return false;
  const [key, state, extra] = action.slice(MODULE_SETTING_AUDIT_PREFIX.length).split('.');
  return extra === undefined && (state === 'enabled' || state === 'disabled') && moduleKeySchema.safeParse(key).success;
});
export const schoolAuditPageSchema = z.array(z.object({
  cursor: safeCursor,
  action: actionCode,
  occurredAt: z.iso.datetime({ offset: true }),
})).max(AUDIT_EVENT_PAGE + 1)
  .refine((rows) => new Set(rows.map(({cursor}) => cursor)).size === rows.length);

export function auditWindowParams(view: AuditWindow) {
  return new URLSearchParams({
    from: view.from, to: view.to, ...(view.prefix ? {prefix: view.prefix} : {}), ...(view.after ? {after: view.after} : {}),
  });
}
const auditPresets = [
  {days: 1, label: 'Last 24 hours'},
  {days: 7, label: 'Last 7 days'},
  {days: 31, label: 'Last 31 days'},
] as const;

function auditBounds(now: Date, days: 1 | 7 | 31) {
  const end = Math.ceil(now.getTime() / 1000) * 1000;
  const utc = (time: number) => new Date(time).toISOString().replace('.000Z', 'Z');
  return {from: utc(end - days * DAY_MS), to: utc(end)};
}

export function defaultAuditBounds(now: Date) {
  return auditBounds(now, 7);
}

export function auditWindowPresets(now: Date, category: unknown) {
  const prefix = knownPrefixes.safeParse(category).data;
  return auditPresets.map(({days, label}) => ({
    label,
    window: {...auditBounds(now, days), ...(prefix ? {prefix} : {})} satisfies AuditWindow,
  }));
}
export function auditTimeLabel(occurredAt: string) {
  // Spring supplies UTC. Preserve sub-second precision when it does.
  if (occurredAt.endsWith('Z')) return occurredAt.slice(0, -1).replace('T', ' ') + ' UTC';
  return new Date(occurredAt).toISOString().slice(0, -1).replace('T', ' ') + ' UTC';
}
