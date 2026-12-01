import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { academicClassSchema, schoolIdSchema } from './contracts';

const PLACEMENT_LIMIT = 100; // Same fixed bound as the existing placement read.
const row = z.object({
  yearId: schoolIdSchema, classId: schoolIdSchema,
  classLabel: academicClassSchema.shape.label, section: academicClassSchema.shape.section,
});
const rows = z.array(row).max(PLACEMENT_LIMIT)
  .refine((value) => new Set(value.map(({yearId}) => yearId)).size === value.length);

export async function exactYearPlacement(token: string, school: string, student: string, year: string) {
  const target = schoolIdSchema.parse(year);
  const path = '/api/v1/schools/' + schoolIdSchema.parse(school) + '/students/' + schoolIdSchema.parse(student) + '/placements';
  const result = await response(path, token);
  // Partial or accepted responses cannot confirm a recorded placement or
  // establish that it is safe to start this year's initial placement.
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    void result.body?.cancel().catch(() => {});
    return { kind: 'unverified' as const };
  }
  const value = rows.parse(await result.json());
  const placement = value.find(({yearId}) => yearId === target);
  if (placement) return { kind: 'placed' as const, placement };
  // A capped list cannot prove the selected year has no row.
  return value.length === PLACEMENT_LIMIT ? { kind: 'unverified' as const } : { kind: 'empty' as const };
}
