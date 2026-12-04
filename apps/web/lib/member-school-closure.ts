import 'server-only';

import { createHash } from 'node:crypto';
import { EncryptJWT, jwtDecrypt } from 'jose';
import { z } from 'zod';
import { response } from './api';
import { calendarDay, calendarWindowSchema } from './calendar-event-contracts';
import { ownStudentSchema } from './student-homework-contracts';

const uuid = z.uuid().refine((value) => value === value.toLowerCase());
const selectionSchema = z.string().max(1900)
  .regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const ownSchoolClosureQuery = z.strictObject({ selection: selectionSchema });
const choiceSchema = z.strictObject({
  closure: uuid, startsOn: calendarDay, endsOn: calendarDay, range: calendarWindowSchema,
}).refine(({ startsOn, endsOn, range }) =>
  startsOn <= endsOn && startsOn <= range.to && endsOn >= range.from);
type ClosureChoice = z.output<typeof choiceSchema>;
const claims = z.object({ school: uuid, binding: z.string().regex(/^[a-f0-9]{64}$/), choice: choiceSchema });
const binding = (token: string) => createHash('sha256').update(token).digest('hex');
const issuer = 'eduverse-web';
const audience = 'eduverse-own-school-closure';

export const schoolClosureUrl = (school: string, selection: string) =>
  '/workspace/' + uuid.parse(school) + '/my-calendar/closure?' + new URLSearchParams({ selection });

export async function sealOwnSchoolClosure(key: Uint8Array, token: string, school: string, choice: ClosureChoice) {
  return new EncryptJWT(claims.parse({ school, binding: binding(token), choice }))
    .setProtectedHeader({ alg: 'dir', enc: 'A256GCM' }).setIssuer(issuer).setAudience(audience)
    .setIssuedAt().setExpirationTime('10m').encrypt(key);
}
export async function openOwnSchoolClosure(key: Uint8Array, token: string, school: string, selection: string) {
  if (!selectionSchema.safeParse(selection).success) return null;
  try {
    const { payload } = await jwtDecrypt(selection, key, {
      issuer, audience, keyManagementAlgorithms: ['dir'], contentEncryptionAlgorithms: ['A256GCM'],
      requiredClaims: ['iat', 'exp'], maxTokenAge: '10m',
    });
    const selected = claims.parse(payload);
    return selected.school === school && selected.binding === binding(token) ? selected.choice : null;
  } catch { return null; }
}

function fullJson(reply: Response) {
  return reply.status === 200 && !reply.headers.has('Content-Range') &&
    reply.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() === 'application/json';
}
export async function canCheckOwnSchoolClosure(token: string, school: string) {
  try {
    const reply = await response('/api/v1/schools/' + uuid.parse(school) + '/my-student', token);
    if (!fullJson(reply)) {
      void reply.body?.cancel().catch(() => {});
      return false;
    }
    return ownStudentSchema.safeParse(await reply.json()).success;
  } catch { return false; }
}

const recorded = z.strictObject({
  id: uuid, startsOn: calendarDay, endsOn: calendarDay, scope: z.literal('SCHOOL_WIDE'),
});
export async function readVerifiedOwnSchoolClosure(token: string, school: string, choice: ClosureChoice) {
  try {
    const reply = await response('/api/v1/schools/' + uuid.parse(school) +
      '/my-calendar/closures/' + uuid.parse(choice.closure), token);
    if (!fullJson(reply) || !reply.headers.get('Cache-Control')?.split(',')
      .some((entry) => entry.trim().toLowerCase() === 'no-store')) {
      void reply.body?.cancel().catch(() => {});
      return null;
    }
    const result = recorded.safeParse(await reply.json());
    if (!result.success || result.data.id !== choice.closure ||
        result.data.startsOn !== choice.startsOn || result.data.endsOn !== choice.endsOn) return null;
    return result.data;
  } catch { return null; }
}
