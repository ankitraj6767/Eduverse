import 'server-only';

import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { response } from './api';
import { calendarDay, calendarWindowSchema } from './calendar-event-contracts';
import { childSchema, CHILD_PAGE_SIZE } from './guardian-contracts';
import { readPersonalCalendarPage } from './my-calendar-api';
import { inCalendarRange, MY_CALENDAR_PAGE, publishedCalendarEvent, type PublishedCalendarEvent } from './my-calendar-contracts';

const uuid = z.uuid().refine((value) => value === value.toLowerCase());
const selection = z.string().max(3400)
  .regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const linkedClosureQuery = z.strictObject({ selection });
const scope = z.enum(['SCHOOL_WIDE', 'RECORDED_CLASS']);
const event = publishedCalendarEvent.and(z.object({ id: uuid, kind: z.literal('CLOSURE') }));
const origin = z.strictObject({ event, scope, range: calendarWindowSchema }).refine(({event, scope, range}) =>
  inCalendarRange(event, range) && (scope === 'SCHOOL_WIDE' ? event.classLabel === null : event.classLabel !== null));
const choice = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('children'), origin, after: uuid.optional() }),
  z.strictObject({ kind: z.literal('child'), origin, child: uuid, after: uuid.optional() }),
]);
type LinkedClosureOrigin = z.output<typeof origin>;
type LinkedClosureChoice = z.output<typeof choice>;
const claims = z.object({ school: uuid, binding: z.string().regex(/^[a-f0-9]{64}$/), choice });
const binding = (token: string) => createHash('sha256').update(token).digest('hex');
const issuer = 'eduverse-web', audience = 'eduverse-linked-school-closure';

export function linkedClosureOrigin(row: PublishedCalendarEvent, schoolWide: boolean, range: z.output<typeof calendarWindowSchema>) {
  if (row.kind !== 'CLOSURE' || !schoolWide && (row.classLabel === null || row.section === null)) return null;
  const proof = origin.safeParse({ event: row, scope: schoolWide ? 'SCHOOL_WIDE' : 'RECORDED_CLASS', range });
  return proof.success ? proof.data : null;
}

export async function linkedClosureUrl(key: Uint8Array, token: string, school: string, selected: LinkedClosureChoice) {
  const ticket = await new EncryptJWT(claims.parse({ school, binding: binding(token), choice: selected }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
  return '/workspace/' + school + '/my-calendar/linked-closure?' + new URLSearchParams({ selection: ticket });
}

export async function openLinkedClosure(key: Uint8Array, token: string, school: string, ticket: string) {
  if (!selection.safeParse(ticket).success) return null;
  try {
    const { payload } = await jwtDecrypt(ticket, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const selected = claims.parse(payload);
    return selected.school === school && selected.binding === binding(token) ? selected.choice : null;
  } catch { return null; }
}

function fullJson(result: Response) {
  const media = result.headers.get('Content-Type');
  return result.status === 200 && !result.headers.has('Content-Range') && media !== null &&
    !media.includes(',') && media.split(';', 1)[0]?.trim().toLowerCase() === 'application/json';
}
const schoolPath = (school: string) => '/api/v1/schools/' + uuid.parse(school);

export async function stillPublishedLinkedClosure(token: string, school: string, selected: LinkedClosureOrigin) {
  const { event, scope, range } = selected;
  const fresh = await readPersonalCalendarPage(token, school, range);
  return fresh.rows.slice(0, MY_CALENDAR_PAGE).some((row) => row.kind === 'CLOSURE' &&
    row.id === event.id && row.title === event.title && row.startsOn === event.startsOn && row.endsOn === event.endsOn &&
    row.classLabel === event.classLabel && row.section === event.section &&
    (scope === 'SCHOOL_WIDE' ? fresh.explicitSchoolWideRows.has(row.id) : row.classLabel !== null && row.section !== null));
}

const children = z.array(childSchema.extend({ studentId: uuid })).max(CHILD_PAGE_SIZE + 1);
export async function readLinkedClosureChildren(token: string, school: string, after?: string) {
  const query = new URLSearchParams({ limit: String(CHILD_PAGE_SIZE + 1), ...(after ? { after: uuid.parse(after) } : {}) });
  const result = await response(schoolPath(school) + '/my-children?' + query, token);
  if (!fullJson(result)) {
    void result.body?.cancel().catch(() => {});
    return null;
  }
  const list = children.safeParse(await result.json());
  if (!list.success || !list.data.every(({ studentId }, i) => {
    const previous = list.data[i - 1]?.studentId ?? after;
    return !previous || studentId > previous;
  })) return null;
  const rows = list.data.slice(0, CHILD_PAGE_SIZE);
  return { rows, next: list.data.length > CHILD_PAGE_SIZE ? rows.at(-1)?.studentId : undefined };
}

const recorded = z.strictObject({ id: uuid, startsOn: calendarDay, endsOn: calendarDay, scope });
export async function readExactLinkedClosure(token: string, school: string, child: string, selected: LinkedClosureOrigin) {
  const result = await response(schoolPath(school) + '/my-calendar/children/' + uuid.parse(child) +
    '/closures/' + selected.event.id, token);
  const cache = result.headers.get('Cache-Control')?.toLowerCase().split(',').map((part) => part.trim());
  if (!fullJson(result) || !cache?.includes('no-store') || cache.some((part) => /^public(?:\s*=|$)/.test(part))) {
    void result.body?.cancel().catch(() => {});
    return null;
  }
  const verified = recorded.safeParse(await result.json());
  if (!verified.success || verified.data.id !== selected.event.id || verified.data.startsOn !== selected.event.startsOn ||
      verified.data.endsOn !== selected.event.endsOn || verified.data.scope !== selected.scope) return null;
  return verified.data;
}
